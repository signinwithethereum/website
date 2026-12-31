---
title: SIWE and the PQAI transition
description: What Ethereum’s post-quantum and post-AI work means for people signing in, developers integrating SIWE and wallets changing keys.
outline: 2
---

# SIWE and the PQAI transition

_Updated 31 December 2026_

**SIWE needs to follow your account’s current signing rules.** When you retire a key, it should stop working for sign-in even if your Ethereum address stays the same.

To prepare for [Ethereum’s post-quantum and post-AI transition (PQAI)](https://blog.ethereum.org/2026/12/08/pqai-2), we tested all five SIWE libraries. We’re drafting a [verification profile for ERC-4361](#verification-profile). It will describe how apps can check which signatures an account accepts today.

In our [latest local tests](/docs/pqai-tests), all five libraries accepted a fresh signature from a key the account had retired under proposed Ethereum rules. The wallet itself rejected the signature. We tested the rules in Ethereum’s execution model, without using a live network.

## In brief

- [Most users](#users) can keep signing in as usual. There’s one precaution for people who deliberately keep a public key hidden.
- [Developers integrating SIWE](#developers) can keep the [ERC-4361](https://eips.ethereum.org/EIPS/eip-4361) version 1 message. Review [what a session unlocks](#whats-at-risk) and test what happens when a wallet retires a key.
- [Our roadmap](#roadmap) runs through January. One [open question](#open-questions) is when a key change should end an existing session.

## What’s at risk? {#whats-at-risk}

Signing a SIWE message doesn’t send a transaction. Some wallets separately require an onchain approval. The app verifies the message before signing you in. What happens next depends on the permissions the app gives you.

Suppose you replace a compromised key but keep your Ethereum address. If an app still trusts the old key, someone who has it could sign in as you. Depending on the app, that could let them read private data, create API keys, change a payout address or use permissions you’ve delegated.

## What’s changing for users? {#users}

For most people, signing in works as before. Check the site and the account in your wallet before you sign. You don’t need to move funds, register a key or sign a migration message to keep using SIWE.

[No publicly known quantum computer can break Ethereum’s signatures today](https://pq.ethereum.org/faq/). So why are we talking about keys now?

You can receive ETH without revealing the public key behind your address. Signing in is different. With a standard Ethereum signature (ECDSA), anyone who has the message and signature can [recover the public key](https://viem.sh/docs/utilities/recoverPublicKey). That includes the app you signed in to, even if you’ve never sent a transaction.

**If you keep a vault’s public key hidden, use a separate key for sign-in.** This precaution matters for strategies like [bunker mode](https://ethlabs.org/writings/pqai-accounts-today.html). If you’ve already signed in with the vault key, assume the app could recover its public key. Signing the message doesn’t publish it onchain or give the app your private key.

If you switch to a new address, check how the app links accounts first. An app may treat the new address as a new user.

## What’s changing for developers integrating SIWE? {#developers}

An app can verify an ECDSA signature offline by recovering the signer’s address and comparing it with the address in the SIWE message. That check gives the same answer even after the wallet changes its rules.

We tested the TypeScript, Python, Rust, Go and Ruby libraries with a node configured for each. TypeScript ran twice, with ethers and viem. We kept the SIWE v1 message and changed who could sign for the account.

| What changed | What the libraries accepted |
| --- | --- |
| [A smart account changed its owner](/docs/smart-accounts#pqai-tests) | All six configurations accepted the new post-quantum key and rejected fresh proofs from the previous owner. |
| [An address delegated to wallet code](/docs/smart-accounts#eip-7702-delegated-eoas) | All six accepted a fresh proof from the original ECDSA key. Under ordinary EIP-7702 that key can still replace the delegate. |
| [The network model disabled the original key](/docs/pqai-tests#native-retirement) | All six still accepted it. None asked the wallet to check that proof. |

### What permanent retirement means for SIWE

In the [Ethereum execution model we tested](https://github.com/ethereum/execution-specs/releases/tag/tests-hegota-devnet%40v1.0.0), we kept the same address and wallet code. We used the draft [EIP-7851](https://eips.ethereum.org/EIPS/eip-7851) transition to disable the original key. The model refused transactions from that key. Under the draft [EIP-8151](https://eips.ethereum.org/EIPS/eip-8151) rules, ordinary onchain recovery stopped returning the address for its signature. An app recovering the address offline still got a match.

The result matters even if you already check every nonce. Someone holding the old key can sign a **new** challenge. A single-use nonce prevents replay. To learn whether the account still accepts the signer, the app needs to check the current rules on the chain it trusts.

These were local tests of [proposed network changes](https://eips.ethereum.org/EIPS/eip-8081). They establish no activation date or migration deadline.

### A verification profile for ERC-4361 {#verification-profile}

Our draft keeps the SIWE v1 message. The goal is to let people keep signing in with their upgraded wallets while preventing a retired key from granting access on its own.

When an account requires wallet approval, the app should check the wallet’s current rules on the expected chain. If the wallet rejects the signature or the node is unavailable, the app should stop sign-in. Falling back to address recovery could let the old key back in.

We’re also testing the [proposal for off-chain signature checks](https://ethereum-magicians.org/t/30953/1). It asks for approval at both the latest and finalized blocks. For wallets that register each message onchain, [the login can expire while the app waits](/docs/pqai-tests#login-deadline). A fresh nonce means a new approval, so the wait can recur on every login.

The profile is a proposal. We’re still deciding [when to require wallet approval for delegated accounts](#open-questions). The library defaults haven’t changed.

### What you can do today

1. [Choose the chain for the account](/docs/pqai-tests#cross-chain) before issuing the challenge. Check the expected origin, URI, chain ID and time window. Issue a [single-use nonce](/docs/sessions#nonce-storage) and consume it atomically before creating a session.
2. Test [smart account verification](/docs/smart-accounts) on each chain you support. If your app requires [ERC-1271](https://eips.ethereum.org/EIPS/eip-1271) approval, [verify that the wallet actually gets called](/docs/security-considerations#signature-verification).
3. Preserve the proof bytes your wallet supplies. A [Safe can accept an empty proof](/docs/pqai-tests#safe-approvals) and reject the same field padded with zeros.
4. Review what a signed-in user can do. Test how your app [revokes existing sessions](/docs/sessions#revocation) when a wallet removes a signer. A key change doesn’t clear an app’s session cookie.

If you build a wallet, give integrators a signed SIWE example they can verify before and after a key change. Include an [ERC-6492](https://eips.ethereum.org/EIPS/eip-6492) example if the wallet can sign in before deployment.

## Our roadmap {#roadmap}

By the end of January 2027, we want developers to know which wallets their integration supports, how fresh their account data needs to be and how to handle a key change. [Ethereum’s roadmap](https://pq.ethereum.org/plan/) covers network changes. There’s no SIWE migration deadline.

**December 2026.** We reproduced the 150 original verification decisions and published [the expanded tests and result tables](/docs/pqai-tests#reproduction). They cover key retirement, wallet approvals, proof formats and session decisions. A [separate timing test](/docs/pqai-tests#expiry) showed how two verifiers could disagree at the approval deadline.

**Mid-January.** Test an option in TypeScript and Go that asks the wallet to approve each sign-in. Measure the extra time it takes and check what happens when the node is unavailable.

**By 31 January.** Publish guidance for all five libraries on distinguishing delegation from key retirement and handling active sessions when a key changes. Set out which changes belong in the libraries and which need discussion in the SIWE standard.

The same tests give us a way to check security reports as AI tools get better at finding software flaws. We can reproduce a report across all five libraries and track which versions need a fix.

## Open questions {#open-questions}

- **When should SIWE require wallet approval for delegated accounts?** [EIP-7702 delegation](/docs/smart-accounts#eip-7702-delegated-eoas) leaves the original key active. Some wallets rely on that key for sign-in. Requiring ERC-1271 approval for every delegated account could lock those users out.
- **How fresh must account state be for a sign-in?** Apps need trusted chain state to [detect key retirement](/docs/pqai-tests#native-retirement). Waiting for finality can [outlast the sign-in deadline](/docs/pqai-tests#login-deadline). Asking a third-party node for updates can reveal which addresses the app checks.
- **Will the library defaults change?** We’ll use the [TypeScript and Go trials](#roadmap) to see which wallets work, how long verification takes and what happens when a node is unavailable.
- **When should existing sessions lose access after a signing key changes?** In our [Safe test](/docs/pqai-tests#safe-approvals), the wallet still approved the original message after we changed the owner. When is it enough to [recheck that approval](/docs/sessions#revocation), and when should the app ask the user to sign in again?
