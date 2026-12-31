---
title: PQAI test results
description: What five SIWE libraries accepted after a key change, how Safe handled empty and wrapped proofs, and when a login can expire while waiting for approval.
outline: 2
---

# PQAI test results

_31 December 2026_

**Will a verifier accept a retired key?** In a local test of proposed Ethereum
rules, the wallet rejected a fresh signature from the retired key. All six
SIWE configurations accepted it. Recovering the address offline still worked.

We tested five SIWE libraries, running TypeScript with both ethers and viem.
Every configuration had RPC access. We recorded the library result, the
account’s answer and, in separate application tests, whether to grant access.
We kept the [SIWE v1 message](/docs/message) throughout.

The tests used local accounts. The retirement experiment ran draft network
rules. The session tests used an illustrative clock. See the [PQAI roadmap](/pqai)
for what this means for your integration.

## Retiring the original key {#native-retirement}

Under [EIP-7702](https://eips.ethereum.org/EIPS/eip-7702), an account can
delegate to wallet code and still use the original key to change that
delegation. In our [first tests](/docs/smart-accounts#pqai-tests), all six configurations
accepted that key’s signature even when the delegated wallet rejected it.

We tested retirement separately in the [Ethereum execution specification](https://github.com/ethereum/execution-specs/tree/370d8cba2b165287e5c99c9828ece9e869358d5a/src/ethereum/forks/bogota)
for the [Hegotá devnet-1 test release](https://github.com/ethereum/execution-specs/releases/tag/tests-hegota-devnet%40v1.0.0).
We delegated an address to a wallet with a different owner. We then used
the draft [EIP-7851](https://eips.ethereum.org/EIPS/eip-7851) transition
to disable the original key. The address and wallet implementation stayed
the same. Both keys used ECDSA so we could isolate the change in authority.

The execution model [refused transactions from the original key](https://github.com/ethereum/execution-specs/blob/370d8cba2b165287e5c99c9828ece9e869358d5a/src/ethereum/forks/bogota/fork.py#L585-L594)
and ignored a later attempt to clear the delegation. We checked four proofs.

| Proof after retirement | Wallet’s ERC-1271 answer | SIWE configurations that accepted |
| --- | --- | --- |
| Original key, fresh challenge | Invalid | 6 of 6 |
| Original key, exact proof saved before delegation | Invalid | 6 of 6 |
| Wallet owner, fresh challenge | Valid | 6 of 6 |
| Unrelated key, fresh challenge | Invalid | 0 of 6 |

For the fresh original-key proof, the six clients together made one
`eth_chainId` request and **no** `eth_getCode` or `eth_call` requests.
Under the draft [EIP-8151](https://eips.ethereum.org/EIPS/eip-8151) rules,
the [EVM recovery precompile](https://github.com/ethereum/execution-specs/blob/370d8cba2b165287e5c99c9828ece9e869358d5a/src/ethereum/forks/bogota/vm/precompiled_contracts/ecrecover.py#L89-L112)
returned empty bytes for that proof. When the wallet owner explicitly
authorized the same input with [VOUCH](https://eips.ethereum.org/EIPS/eip-8565),
the precompile returned the address for that execution. A separate call
again returned empty bytes.

We ran signed transactions inside one synthetic block and exposed each
state to the clients over local RPC. This experiment measured no public
network behavior. In a separate test app, consuming the nonce prevented
reuse of the saved proof. Rejecting a **fresh** proof from the retired key
required checking current authority. A cached session stayed active until
the app rechecked it.

## Empty proofs on Safe {#safe-approvals}

We deployed a one-owner Safe 1.5.0 and used [SignMessageLib](https://github.com/safe-fndn/safe-smart-account/blob/dc437e8fba8b4805d76bcbd1c668c9fd3d1e83be/contracts/libraries/SignMessageLib.sol#L19-L26)
to approve one SIWE message digest. The [Safe handler](https://github.com/safe-fndn/safe-smart-account/blob/dc437e8fba8b4805d76bcbd1c668c9fd3d1e83be/contracts/handler/CompatibilityFallbackHandler.sol#L73-L86)
checks that approval when the signature contains zero bytes. We compared it
with an [Ethlabs account](https://github.com/ethlabs-org/PQAI-Accounts/blob/d4d93bcfccb1dc2e85bbdd462ac960af2152e344/src/SimpleBunkerModeAccount.sol#L202-L220)
that checks the registered digest regardless of the proof bytes.

| Proof for an approved digest | Direct Safe call | Direct Ethlabs call | SIWE accepts for Safe |
| --- | --- | --- | --- |
| Empty (`0x`) | Valid | Valid | 4 of 6 |
| 31 zero bytes | Reverted | Valid | 0 of 6 |
| 32 zero bytes | Reverted | Valid | 0 of 6 |

TypeScript with ethers, Python, Rust and Go accepted the approved empty
proof. TypeScript with viem reported a signature mismatch. Ruby reported an
RPC error. The validator shared by the tested viem and Ruby versions reverted
when we called it separately with the empty proof. Omitting the signature
field entirely stopped our test harness before it called any library.

Changing the Safe owner left the approval intact. Changing just the SIWE
nonce produced a new digest, which the Safe refused with an empty proof.
**Preserve the exact proof bytes.** Padding the empty proof to 32 bytes
would turn a valid Safe approval into a failed check.

## Wrapped proofs {#wrapped-proofs}

We used the same [ERC-6492](https://eips.ethereum.org/EIPS/eip-6492#verifier-side)
proof from owner A before and after the Safe was deployed. All six clients
accepted it both times. Once owner B replaced A, none accepted A’s proof.
All six accepted B’s wrapped proof for a new challenge.

We also tested a wrapper carrying a signed approval transaction for an
already deployed Safe. Its inner proof was empty.

| Check | Result |
| --- | --- |
| Ask the Safe directly before approval | Reverted |
| Simulate the wrapper’s preparation call and retry | All six accepted |
| Ask the Safe directly after the simulation | Reverted |
| Record the approval on the local chain and ask the Safe again | Valid |

The simulation changed no persistent state. If your app requires approval
in the block you selected, distinguish a direct wallet answer from one
that succeeds only after simulated preparation. The [proposed off-chain
verification rules](https://ethereum-magicians.org/t/30953/1) would skip
the preparation call once the account has code. In our test, the inner
proof alone started working only after the approval was recorded.

## The login deadline {#login-deadline}

A sign-in can expire while the app waits for approval, even if the wallet
was deployed years ago. A wallet that approves each message hash onchain
needs a new approval for every fresh nonce. Under
Rule 4 of the [proposed off-chain verification rules](https://ethereum-magicians.org/t/30953/1),
the wallet must approve a live request at both `latest` and `finalized`.
This is a proposed policy. [ERC-4361](https://eips.ethereum.org/EIPS/eip-4361)
doesn’t require these two reads.

We tested an already deployed approval registry with a five-minute login
deadline and a 30-minute wallet approval. We called the contract at two
[pinned local block hashes](https://eips.ethereum.org/EIPS/eip-1898).
We chose which earlier block represented finalized state and supplied the
times below. **We didn’t measure how long finality takes on a network.**

| Time since issue | Latest approves | Finalized approves | App decision |
| --- | --- | --- | --- |
| 60 seconds | Yes | No | Wait without consuming the nonce |
| 120 seconds | Yes | Yes | Issue one session if the challenge is unused |
| 300 seconds | Yes | Yes | Reject at the login deadline |
| 480 seconds | Yes | Yes | Reject the expired challenge |

The last three rows are alternative times for the first agreement. If the
approval reaches both states only after eight minutes, there’s no time when
this login can succeed. Issuing another challenge starts the wait again.

We also tested Rule 5’s recheck of an existing session. In our app, changing
the signer left the approved digest valid. Revocation at the head blocked
access, as did a missing required read. When both states showed revocation,
the app ended the session. Even with a valid approval, a session ended at
its own 15-minute deadline. Rechecking an existing session never issued a
new one. All 12 [login and session](/docs/sessions) cases matched these
application rules.

## Pending and mined blocks {#expiry}

We repeated the 25 [December 15 cases](/docs/smart-accounts#pqai-tests)
on seven fresh local chains. All three runs with the original versions
matched the archived 150 client decisions. Three of four runs with the newer
versions also matched. In the remaining run, only Rust rejected the proof
exactly at the Ethlabs account’s approval deadline. The wallet still
approved it at the mined block. This was the wallet’s own time limit,
separate from the sign-in deadline in the previous test.

In a separate experiment, we traced both Rust versions. The
[contract verifier](https://github.com/signinwithethereum/siwe-rs/blob/7efd5b55a387284c46f659f27fda2cef23b0e595/src/eip1271.rs#L40-L50)
used [Alloy’s default](https://docs.rs/alloy-provider/1.8.3/src/alloy_provider/provider/trait.rs.html#197-199)
of `pending`. While the mined block stayed fixed, the pending timestamp
advanced past the deadline. Rust then rejected the proof and the other
five configurations accepted it. After we mined a block one second past
the deadline, all six rejected it.

This reproduced the discrepancy on both versions. We didn’t record the
pending timestamp in the original differing run. When comparing verifiers,
record the block each one actually queried.

## One address on two chains {#cross-chain}

We deployed the same registry at the same address on two local chains.
Only one approved its challenge. Our test app bound each profile to its
expected chain before issuing a nonce. A successful login on the second
chain gave no access to the first profile.

We also tested the [proposed ERC-8587 follower](https://github.com/AnkushinDaniil/ERCs/blob/e88d5cbbb42c9c85b2a60e0b90050a06b87095a8/ERCS/erc-8587.md#L173-L234)
with a local reader that copied keys from the home chain. After the home
key changed, the follower kept accepting the old key beyond its 60-second
`maxAge`. The limit applied to incoming updates. The follower rejected a
62-second-old update and switched keys only when a fresh update arrived.
This exercised the reference sync logic with a test relay. We didn’t test a
bridge or a live follower network.

## Setup and downloads {#reproduction}

We built both sets of library versions from the linked source revisions
and used the same verification options for each pair.

| Library | 15 December | 21 December | Configuration |
| --- | --- | --- | --- |
| TypeScript | [4.2.1](https://github.com/signinwithethereum/siwe/tree/3829570877743037e08ce5b1663519d18ff67300) | [4.2.2](https://github.com/signinwithethereum/siwe/tree/e9f6d54b67a15cf7d91800a6f63fba04a6c7b3c5) | ethers 6.16.0 and viem 2.47.5 separately |
| Python | [5.1.0](https://github.com/signinwithethereum/siwe-py/tree/b303f3094ebc59bf86c44a03386ab021e05f32a4) | [5.1.1](https://github.com/signinwithethereum/siwe-py/tree/ed667aa810bd41b8f9aadbefec4d48547437dc75) | Web3 8.0.0 |
| Rust | [0.8.1](https://github.com/signinwithethereum/siwe-rs/tree/a081a5dc1974a8a0e105457f6a91f3be82c45932) | [0.8.2](https://github.com/signinwithethereum/siwe-rs/tree/7efd5b55a387284c46f659f27fda2cef23b0e595) | Alloy enabled, RPC URL |
| Go | [1.0.0](https://github.com/signinwithethereum/siwe-go/tree/be7c5f0460bdb12b46a735581d3c1c03ccd9f123) | [1.0.1](https://github.com/signinwithethereum/siwe-go/tree/ceb4eeb7843d72761fb89b7b328fc4bc171d67cc) | Built-in contract verifier |
| Ruby | [0.3.0](https://github.com/signinwithethereum/siwe-ruby/tree/07481a268a2487458c84e6594300497858ab5142) | [0.3.1](https://github.com/signinwithethereum/siwe-ruby/tree/5f6f927967bed56750cf6b7348105144d4508f04) | Built-in HTTP RPC client |

To compare your integration, start a fresh local chain. We used Anvil
1.5.1 with Prague rules and chain ID 31337 for the Ethlabs and Safe tests.
Give every verifier the same SIWE text, proof bytes and expected domain,
URI, chain and nonce. At each state, compare the account’s direct answer
with the library result. After a key change, test both a saved proof and a
new challenge. Test [session revocation](/docs/sessions#revocation) separately.

### Download the results

| Tab-separated file | Cases | How to read it |
| --- | ---: | --- |
| [Ethlabs](/pqai-tests/december-2026.tsv) | 25 | The December 15 table. Go distinguishes recovery from contract approval. See the [expiry exception](#expiry) in one later run. |
| [Native retirement](/pqai-tests/native-2026.tsv) | 10 | Compare offline recovery with the precompile and wallet answers. The last three columns count RPC requests across all six clients per proof. |
| [Safe and ERC-6492](/pqai-tests/safe-2026.tsv) | 28 | `direct` gives the wallet answer for raw proofs and the [reference validator](https://github.com/ethereum/ERCs/blob/cbaa163da779afd76bd68817116fa612dc548b62/ERCS/erc-6492.md#L98-L210) result for wrappers. We skipped two omitted inputs. |
| [Sign-in and rechecks](/pqai-tests/sessions-2026.tsv) | 12 | Times are in seconds. `modeled_finalized` gives the answer at the selected earlier block. `observed` is the app’s decision. |

We reconstructed the original runner and compared its results with the
archived Ethlabs table. A matching run had 72 accepts, 72 negatives and six
Ruby RPC errors. The tables distinguish Ruby’s `rpc-error` and Rust’s
`query-revert` from other negative responses. H1 and H2 identify two
different challenges within each test. In the Safe test only the nonce
changes. In the session test H2 also has a later issue time and deadline.

Both sets of versions returned identical results for the 156 Safe checks
and the 60 native retirement checks. The login, session and cross-chain
decisions came from our test application. They describe the policies we
tested and don’t change any library defaults.
