---
title: Smart accounts
description: "How to verify SIWE signatures from contract accounts: EIP-1271, ERC-6492 for accounts that are not deployed yet, and EIP-7702 delegated EOAs."
---

# Smart accounts

For an externally owned account (EOA), a verifier can recover the signing
address offline from a standard ECDSA signature and the
[EIP-191](https://eips.ethereum.org/EIPS/eip-191) message digest. Recovery
alone cannot tell you what code or signing policy the account has today.

For a contract account, ask the account whether it accepts the signature.
The answer can change when an owner rotates a key or the wallet changes its
verification rules.

| Case | What to check |
| --- | --- |
| Ordinary EOA | Recover the signer and compare the address |
| Deployed contract | Call [EIP-1271](https://eips.ethereum.org/EIPS/eip-1271) `isValidSignature` on the account |
| Wrapped signature | Simulate [ERC-6492](https://eips.ethereum.org/EIPS/eip-6492) validation, including for accounts already deployed |
| Delegated EOA | Check which signing paths your app accepts [under EIP-7702](#eip-7702-delegated-eoas) |

::: warning
For chain checks, use a trusted RPC endpoint on the chain named by the
message’s `Chain ID`. Check the expected chain on the server and verify the
endpoint’s network. An address can have different code on different chains.
If a required check fails, stop sign-in.
:::

## EIP-1271: deployed accounts

EIP-1271 gives a contract one method:

```solidity
function isValidSignature(bytes32 _hash, bytes memory _signature)
  external
  view
  returns (bytes4 magicValue);
```

The verifier hashes the SIWE message per EIP-191, calls `isValidSignature` on
the account with that hash and the signature bytes, and treats the signature as
valid if the return value is the magic value `0x1626ba7e`, which is
`bytes4(keccak256("isValidSignature(bytes32,bytes)"))`. Anything else, including
a revert, means no.

The account defines the rules. A Safe can count owner signatures against its
threshold. A passkey wallet can verify a P-256 signature. A successful call
tells you the account accepts that signature at the checked block. It does
not identify the signing algorithm or guarantee the answer will stay the same.

## ERC-6492: accounts that do not exist yet

Modern smart-account wallets give a user an address before anything is deployed.
The address is deterministic, a function of the factory and the deployment
arguments, and deployment is deferred until the account first needs to send a
transaction. Signing in is not a transaction, so a person can perfectly
reasonably sign in from an account that has no code at all.

`isValidSignature` cannot be called on an address with no code. ERC-6492 solves
this by wrapping the signature so it carries its own deployment instructions:

```
abi.encode(factory, factoryCalldata, originalSignature) || magicSuffix
```

The magic suffix is 32 bytes of `0x6492…6492`, which is how a verifier
recognizes a wrapped signature without trying to decode it first. The verifier
can run a universal validator through `eth_call`. For an undeployed account,
the validator simulates factory deployment and calls `isValidSignature` on
the account. The node discards state changes. The user pays no transaction
fee, though the simulation still consumes RPC resources.

The wrapper can also carry a preparation call. If the wallet is already
deployed, check the inner signature against its current code first. If that
fails, the ERC-6492 procedure simulates preparation and retries. Keep these
calls in simulation. Signing in should never broadcast a factory transaction.

## Which check runs first? {#versions-reviewed}

[ERC-6492](https://eips.ethereum.org/EIPS/eip-6492#verifier-side) specifies
wrapper detection first, then ERC-1271 for accounts with code, then recovery
for accounts without code.

On 15 December 2026 we reviewed the following versions. In all five, a
matching ordinary ECDSA signature can succeed before the library asks the
account to approve it. The table shows where the built-in checks run.

| Library | Verification order |
| --- | --- |
| [TypeScript 4.2.1](https://github.com/signinwithethereum/siwe/blob/3829570877743037e08ce5b1663519d18ff67300/packages/siwe/lib/client.ts#L519-L596) | Recover first. On failure or mismatch, try the configured wallet adapter. |
| [Python 5.1.0](https://github.com/signinwithethereum/siwe-py/blob/b303f3094ebc59bf86c44a03386ab021e05f32a4/siwe/siwe.py#L451-L517) | Recover first. With a provider, check the chain and route to 6492 or 1271 on failure or mismatch. |
| [Rust 0.8.1](https://github.com/signinwithethereum/siwe-rs/blob/a081a5dc1974a8a0e105457f6a91f3be82c45932/src/lib.rs#L654-L716) | With Alloy and an RPC URL, check the chain ID first. Handle wrappers before recovery. Try 1271 if recovery fails. |
| [Go 1.0.0](https://github.com/signinwithethereum/siwe-go/blob/be7c5f0460bdb12b46a735581d3c1c03ccd9f123/siwe.go#L428-L453) | Recover first. On failure or mismatch, call the optional contract verifier. |
| [Ruby 0.3.0](https://github.com/signinwithethereum/siwe-rb/blob/07481a268a2487458c84e6594300497858ab5142/lib/siwe/message.rb#L171-L244) | Recover first. With an RPC client, check the chain and run the universal validator on failure or mismatch. |

If you require approval by the account’s current code, check that your
integration actually calls the account. The [PQAI roadmap](/pqai) explains
why this matters when a wallet changes keys.

## What happened when we changed keys? {#pqai-tests}

On 15 December 2026 we ran 25 cases on a local Ethereum chain using the
[Ethlabs account contracts](https://github.com/ethlabs-org/PQAI-Accounts/tree/d4d93bcfccb1dc2e85bbdd462ac960af2152e344).
We tested the [versions above](#versions-reviewed) with RPC enabled. TypeScript
ran twice, with ethers 6.16.0 and viem 2.47.5. We compared each result with
a direct ERC-1271 call at the same block whenever the address had code.

### A wallet changes its owner

We deployed [SimpleSphincsAccount](https://github.com/ethlabs-org/PQAI-Accounts/blob/d4d93bcfccb1dc2e85bbdd462ac960af2152e344/src/SimpleSphincsAccount.sol)
through its factory. Owner A signed an ERC-4337 operation to replace itself
with B. Both owners signed fresh SIWE messages before and after the change.

| Key | Before | After |
| --- | --- | --- |
| A | All accepted | All rejected |
| B | All rejected | All accepted |

The address stayed the same. All clients also rejected the original proof
after rotation and a valid proof paired with a different message. The wallet
used a 7,741-byte signature including its type byte. The SIWE message stayed
at version 1.

### An address delegates to wallet code

In a separate experiment, we used [EIP-7702](#eip-7702-delegated-eoas) to
run the same implementation at an existing address. All clients accepted
the current leanSPHINCS owner and rejected the previous owner after rotation.
They also accepted fresh signatures from the original ECDSA key, even though
the contract rejected those signatures.

EIP-7702 leaves that key able to change the delegation. This was a local
comparison of verification rules. The Ethlabs factory deploys a separate
account. A network that permanently disables the original key would require
a separate test.

### A wallet approves individual messages

[SimpleBunkerModeAccount](https://github.com/ethlabs-org/PQAI-Accounts/blob/d4d93bcfccb1dc2e85bbdd462ac960af2152e344/src/SimpleBunkerModeAccount.sol#L202-L220)
checks whether the message hash is registered and ignores the signature
bytes. Changing signers left an existing approval in place. Revoking the
approval or passing its expiry ended it. A fresh nonce produced a different
hash and needed its own approval.

We kept the approved hash fixed and varied the signature field. These
lengths are test inputs. Use the encoding your wallet specifies.

| Verifier | Empty or 31 zero bytes | 32 zero bytes |
| --- | --- | --- |
| Direct ERC-1271 | Accepted | Accepted |
| TypeScript with ethers, Python, Rust and Go | Accepted | Accepted |
| TypeScript with viem | Rejected | Accepted |
| Ruby | RPC error | Accepted |

Test the exact bytes your wallet returns. Treat an RPC error as a failed
check and keep the sign-in pending until you can verify it. Separately,
decide how to [end existing sessions](/docs/sessions#revocation).

## Per-library configuration

### TypeScript

Verification is provider-agnostic. You register a `SiweConfig` once at startup
and `verify()` uses it:

```typescript
import { configure, createConfig } from '@signinwithethereum/siwe'

// Auto-detects whichever of viem or ethers is installed.
configure(await createConfig(process.env.ETH_RPC_URL!))
```

`createConfig(rpcUrl)` is the shortcut: give it an RPC URL and it builds the
adapter for whichever library it finds. Use the explicit constructors when you
already have a client and want the SIWE library to share it; connection
pooling, custom transports, a mocked client in tests:

```typescript
import { createPublicClient, http } from 'viem'
import { configure, createViemConfig } from '@signinwithethereum/siwe'

const publicClient = createPublicClient({ transport: http(process.env.ETH_RPC_URL!) })
configure(await createViemConfig({ publicClient }))
```

`createEthersConfig(provider)` is the equivalent for ethers and auto-detects v5
or v6 at runtime. Both support EIP-1271 and ERC-6492; the viem path needs viem
v2 or newer.

Without an explicit config, the library tries to load ethers. If that
fails, verification returns `SiweErrorType.MISSING_CONFIG`. If ethers
loads without a provider, ordinary recovery can still succeed, but the
library cannot call a contract.

Useful exports:

- `isEIP6492Signature(signature)`: whether a signature carries the wrapper.
- `EIP6492_MAGIC_SUFFIX`: the 32-byte suffix itself.
- `EIP1271_MAGICVALUE`: `'0x1626ba7e'`.
- `SiweErrorType.INVALID_SIGNATURE_CHAIN_ID`: the provider's chain does not match the message's `Chain ID`.

For a backend that is not RPC-shaped at all, a Safe API, a cache, a signing
service, implement `checkContractWalletSignature` on your own `SiweConfig`:

```typescript
import { configure } from '@signinwithethereum/siwe'
import type { SiweConfig } from '@signinwithethereum/siwe'

configure({
  verifyMessage,   // recover the signer from an EIP-191 signature
  hashMessage,     // EIP-191 personal_sign hash
  getAddress,      // normalize to ERC-55 checksum
  checkContractWalletSignature: async (address, message, signature, chainId) => {
    // return true if the account accepts this signature
  },
} satisfies SiweConfig)
```

See the [TypeScript reference](/docs/libraries/typescript) for the full
interface.

### Rust

Contract support lives behind the `alloy` feature:

```toml
[dependencies]
signinwithethereum = { version = "0.8.1", features = ["alloy"] }
```

Then set `rpc_url` on the verification options:

```rust
use signinwithethereum::{Message, VerificationOpts};

let opts = VerificationOpts {
    domain: Some("example.com".parse().unwrap()),
    nonce: Some(stored_nonce),
    uri: Some("https://example.com/login".parse().unwrap()),
    chain_id: Some(1),
    rpc_url: Some("https://eth.llamarpc.com".into()),
    ..Default::default()
};

message.verify(&signature, &opts).await.unwrap();
```

Wrapped signatures require RPC access. Without it, Rust returns
`VerificationError::RpcRequired`. A provider on the wrong network produces
`RpcChainIdMismatch`. Some failed calls to `isValidSignature` surface as
the original recovery error, so the error alone may not tell you whether
the account rejected the signature or the call failed.

### Python

Pass a `web3` provider to `verify()`:

```python
from siwe import SiweMessage
from web3 import HTTPProvider

provider = HTTPProvider("https://eth.llamarpc.com")

message = SiweMessage.from_message(message_string)
message.verify(
    signature,
    domain="example.com",
    nonce=stored_nonce,
    uri="https://example.com/login",
    chain_id=1,
    provider=provider,
)
```

`is_eip6492_signature(signature)` detects the wrapper. Python checks the
provider’s chain ID on the contract path and raises `ChainIdMismatch` for
a mismatch. Some RPC errors surface as `InvalidSignature`.

### Go

Contract verification goes through an interface rather than a concrete client.
`*ethclient.Client` already satisfies `EthCaller`:

```go
type EthCaller interface {
    CallContract(ctx context.Context, call ethereum.CallMsg, blockNumber *big.Int) ([]byte, error)
    ChainID(ctx context.Context) (*big.Int, error)
}
```

Wrap one in a verifier and pass it through `VerifyOptions`:

```go
cl, err := ethclient.Dial("https://eth.llamarpc.com")
verifier := siwe.NewEthCallerVerifier(cl)

res, err := m.VerifyWith(ctx, signature, siwe.VerifyParams{
    Domain:  &domain,
    Nonce:   &nonce,
    URI:     &uri,
    ChainID: &chainID,
}, siwe.VerifyOptions{
    ContractVerifier: verifier,
})
// res.ContractVerified is true when the contract path was used
```

For a non-RPC backend, implement `ContractSignatureVerifier` directly:

```go
type ContractSignatureVerifier interface {
    VerifyContractSignature(
        ctx context.Context,
        address common.Address,
        hash common.Hash,
        sig []byte,
        chainID int,
    ) (bool, error)
}
```

A `nil` `ContractVerifier` disables the fallback. `IsEIP6492Signature`
detects the wrapper. In v1.0.0, the built-in verifier returns
`ErrInvalidSignatureChain` on a chain mismatch. It treats JSON-RPC error
code `3` as a revert and propagates other call errors.

### Ruby

Configure an RPC URL once at boot:

```ruby
Siwe.configure do |c|
  c.rpc_url = ENV["ETH_RPC_URL"]
end

message.verify!(signature: sig, domain: "example.com", nonce: stored_nonce,
                uri: "https://example.com/login", chain_id: 1)
```

Ruby takes the simplest route: when `ecrecover` fails, it makes one
deploy-and-call against the ERC-6492 universal validator, which covers deployed
EIP-1271 wallets and counterfactual ones alike.

Per-call configuration goes through `Siwe::Config.new(rpc_url:)`, or
`Siwe::Config.new(rpc:)` with a pre-built client, anything responding to
`eth_call(to:, data:, block:)` and `chain_id` will do, so a cached client or a
test double drops straight in. `Siwe.eip6492_signature?(hex)` reports the
wrapper. Failures are `:invalid_signature_chain_id` for a chain mismatch and
`:rpc_error` for a transport problem.

## EIP-7702 delegated EOAs

[EIP-7702](https://eips.ethereum.org/EIPS/eip-7702) lets an EOA point at a
contract’s code while keeping its own address. The account can have a 23-byte
delegation indicator and still sign with its original key. A delegate that
implements `isValidSignature` may also accept a different signature. Test both
paths with your wallet.

Decide whether an app requires approval by the account’s current code. In
that case a successful offline recovery alone is insufficient. A provider
configured as a fallback may never be called. Ordinary EIP-7702 delegation
by itself leaves the original key able to change the delegation.

## Checklist

- [ ] An RPC endpoint is configured on the verification path, not just the frontend
- [ ] The RPC is on the chain your messages carry in `Chain ID`
- [ ] You accept a fixed set of chain ids rather than whatever arrives
- [ ] You have signed in once with a deployed contract account, such as a Safe
- [ ] You have signed in once with a wallet that has not been deployed yet
- [ ] An unavailable required check prevents the app from issuing a session
- [ ] The app rejects a fresh challenge signed by a key the account has retired
- [ ] Rate limits account for the contract path costing a network round trip; see [Security considerations](/docs/security-considerations)
