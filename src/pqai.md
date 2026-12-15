---
title: SIWE and the PQAI transition
description: What Ethereum’s post-quantum and post-AI work means for people signing in, developers integrating SIWE and wallets changing keys.
outline: 2
---

# SIWE and the PQAI transition

_15 December 2026_

**SIWE needs to follow your account’s current signing rules.** When you retire a key, it should stop working for sign-in even if your Ethereum address stays the same.

To prepare for [Ethereum’s post-quantum and post-AI transition (PQAI)](https://blog.ethereum.org/2026/12/08/pqai-2), we’re testing how all five SIWE libraries handle key changes. Over the coming months, we’ll work out when apps need to check those rules onchain.

## In brief

- [Most users](#users) can keep signing in as usual. There’s one precaution for people who deliberately keep a public key hidden.
- [Developers integrating SIWE](#developers) can keep the [ERC-4361](https://eips.ethereum.org/EIPS/eip-4361) version 1 message. Check what happens when a wallet retires a key.
- [Our roadmap](#roadmap) runs through January. One [open question](#open-questions) is when apps should check the chain.

## What’s changing for users? {#users}

For most people, signing in works as before. Check the site and the account in your wallet before you sign. You don’t need to move funds, register a key or sign a migration message to keep using SIWE.

[No publicly known quantum computer can break Ethereum’s signatures today](https://pq.ethereum.org/faq/). So why are we talking about keys now?

You can receive ETH without revealing the public key behind your address. Signing in is different. With a standard Ethereum signature (ECDSA), anyone who has the message and signature can [recover the public key](https://viem.sh/docs/utilities/recoverPublicKey). That includes the app you signed in to, even if you’ve never sent a transaction.

**If you keep a vault’s public key hidden, use a separate key for sign-in.** This precaution matters for strategies like [bunker mode](https://ethlabs.org/writings/pqai-accounts-today.html). If you’ve already signed in with the vault key, assume the app could recover its public key. Signing the message doesn’t publish it onchain or give the app your private key.

If you switch to a new address, check how the app links accounts first. An app may treat the new address as a new user.

## What’s changing for developers integrating SIWE? {#developers}

An app can verify an ECDSA signature offline by recovering the signer’s address and comparing it with the address in the SIWE message. That check gives the same answer even after the wallet changes its rules.

We [tested the TypeScript, Python, Rust, Go and Ruby libraries](/docs/smart-accounts#pqai-tests) locally with [two wallets from Ethlabs](https://ethlabs.org/writings/pqai-accounts-today.html).

- **Changing owners.** We replaced one post-quantum signing key with another at the same address. We gave each key a fresh message. All five libraries accepted the new key and rejected the old one.
- **Delegating an address.** We used [EIP-7702](https://eips.ethereum.org/EIPS/eip-7702) to let wallet code run at an existing address. The wallet rejected the original ECDSA key. All five libraries accepted a fresh signature from it. EIP-7702 still lets that key change the delegation.

Both tests used SIWE v1. We configured a node for every library, but a matching ECDSA signature could still succeed before the library asked the wallet for approval. Neither test covered permanent retirement of the original ECDSA key.

### What permanent retirement means for SIWE

[EIP-7851](https://eips.ethereum.org/EIPS/eip-7851) proposes letting an account permanently disable its original key for transactions and delegation changes. [EIP-8151](https://eips.ethereum.org/EIPS/eip-8151) proposes restrictions on signature recovery onchain. Neither would change how your server verifies signatures offline.

For an account that has retired its original key, recovering the right address is no longer enough. The app should check the account’s current rules on the chain named in the message. If the check fails or the chain is unavailable, the app should never fall back to accepting the retired key.

### What you can do today

1. Check the expected origin, URI, chain ID and time window. Issue a [single-use nonce](/docs/sessions#nonce-storage) and consume it atomically before creating a session.
2. Test [smart account verification](/docs/smart-accounts) on each chain you support. If your app requires the account’s approval, require a successful [ERC-1271](https://eips.ethereum.org/EIPS/eip-1271) check on that chain. If the check is unavailable, pause sign-in and let the user retry.
3. Test what happens to [existing sessions](/docs/sessions#revocation) when a wallet removes a signer. A key change doesn’t clear an app’s session cookie.

If you build a wallet, give integrators a signed SIWE example they can verify before and after a key change. Include an [ERC-6492](https://eips.ethereum.org/EIPS/eip-6492) example if the wallet can sign in before deployment.

## Our roadmap {#roadmap}

By the end of January 2027, we want developers to know which wallets their integration supports, when to check the chain and how to handle a key change. Here’s the schedule we’re working towards.

**December 2026.** Publish the tests behind [our results](/docs/smart-accounts#pqai-tests). Document where the libraries disagree, starting with how they handle a message the wallet has already approved onchain.

**Mid-January.** Test an option in TypeScript and Go that asks the wallet to approve each sign-in. Measure the extra time it takes and check what happens when the node is unavailable.

**By 31 January.** Publish guidance for all five libraries on distinguishing delegation from key retirement and handling active sessions when a key changes. Set out which changes belong in the libraries and which need discussion in the SIWE standard.

The same tests give us a way to check security reports as AI tools get better at finding software flaws. We can reproduce a report across all five libraries and track which versions need a fix.

## Open questions {#open-questions}

- **How should apps handle delegation while the original key is still active?** Some EIP-7702 wallets rely on that key for sign-in. Requiring ERC-1271 for every delegated account could lock those users out.
- **Should every sign-in require a chain lookup?** Apps that verify signatures offline would depend on a node. A third-party RPC provider could also see which addresses the app checks.
- **Will the library defaults change?** That decision depends on the compatibility tests. January is our target for guidance. [Ethereum’s roadmap](https://pq.ethereum.org/plan/) covers network changes. There’s no SIWE migration deadline.
