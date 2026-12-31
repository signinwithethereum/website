---
title: Security Considerations
description: The verification parameters that make SIWE safe, including domain, nonce, time, and chain id, and the mistakes that quietly undermine them.
---

# Security Considerations

When implementing Sign in with Ethereum, most security comes down to one principle: **the server must control what gets verified**. The client asks the user to sign a message, but the server decides whether that message is acceptable. This guide covers the verification parameters that enforce that principle and the common mistakes that undermine it.

## Verification Parameters

The `verify()` method accepts parameters that the server asserts against the signed message. If any parameter doesn't match, verification fails with a `SiweError`. These parameters are your primary security controls.

### Domain

**Prevents**: phishing attacks where a malicious site tricks a user into signing a message intended for your app.

The `domain` field binds a SIWE message to a specific origin. Wallets display this to the user, and the server must verify it matches the expected value:

```typescript
const { data } = await siweMessage.verify({
  signature,
  domain: 'example.com', // must match the message's domain field
  nonce: session.nonce,
})
```

**Common mistakes**:

- **Trusting the client-supplied domain**: if you read the domain from the message itself and don't compare it against an expected value, an attacker can substitute any domain. Always pass your known domain to `verify()`.
- **Using the `Host` header without a fallback**: behind reverse proxies, `request.url` may not reflect the public domain. Set an explicit environment variable:

```typescript
domain: process.env.NEXT_PUBLIC_DOMAIN ?? new URL(request.url).host,
```

### Nonce

**Prevents**: replay attacks where a previously signed message is resubmitted.

Bind a server-generated nonce to the sign-in attempt. Use a [server-side nonce store](/docs/sessions#nonce-storage) so only one request can consume it, even if two requests arrive with the same cookie. In this example, `storeNonce` and `consumeNonce` are application functions.

```typescript
// Issue a challenge with a short server-side expiry
session.nonce = generateNonce()
await storeNonce(session.nonce, expiresAt)
await session.save()

// Verify the response
if (!session.nonce) throw new Error('Missing sign-in challenge')
const { data } = await siweMessage.verify({
  signature,
  domain: expectedDomain,
  uri: expectedUri,
  chainId: expectedChainId,
  nonce: session.nonce,
})
// Complete any required wallet checks, then claim the unexpired nonce atomically
if (!(await consumeNonce(session.nonce))) throw new Error('Challenge used or expired')
session.nonce = undefined
await session.save()
```

**Common mistakes**:

- **Reusable nonces**: if you don't clear the nonce after verification, the same signed message can be submitted again.
- **Client-generated nonces**: nonces must come from the server. A client-generated nonce provides no replay protection because an attacker can reuse the signed message with the same nonce.
- **No expiration**: nonces stored without a TTL can accumulate indefinitely. Clean up unused nonces after a few minutes.
- **Weak entropy**: use `generateNonce()` from the SIWE library, which produces 96 bits of cryptographically secure randomness.

### Time Fields

**Prevents**: indefinitely valid messages and premature use.

```typescript
const message = new SiweMessage({
  // ...
  issuedAt: new Date().toISOString(),
  expirationTime: new Date(Date.now() + 5 * 60 * 1000).toISOString(), // 5 minutes
})
```

The `verify()` method automatically checks `expirationTime` and `notBefore` against the current time. You can also verify against a specific time:

```typescript
await siweMessage.verify({
  signature,
  domain: 'example.com',
  nonce: session.nonce,
  time: '2024-10-31T16:30:00Z', // check against this time instead of now
})
```

**Recommendations**:

- Use a short sign-in window. Test whether any required [onchain approval](/docs/pqai-tests#login-deadline) can finish before both the message and nonce expire.
- Use `issuedAt` to detect abnormally old messages even when `expirationTime` is set.
- Account for clock skew between client and server; a few seconds of tolerance is reasonable.
- Use `notBefore` only when you need delayed validity (e.g., scheduled authentication).

### Chain ID

**Prevents**: cross-chain replay attacks where a message signed for one network is used on another.

```typescript
await siweMessage.verify({
  signature,
  domain: 'example.com',
  nonce: session.nonce,
  chainId: 1, // only accept mainnet signatures
})
```

Choose the expected chain on the server before issuing the challenge. Verify that both the signed `Chain ID` and your RPC endpoint match it. The [same address can have different owners or approvals on different chains](/docs/pqai-tests#cross-chain). A valid sign-in on another supported chain must not grant access to a profile bound to this one.

## Server-Side Message Generation

The most secure approach is generating the entire SIWE message on the server, so the client can only sign what the server provides. This eliminates any possibility of parameter tampering:

```typescript
// Server generates the full message
app.get('/api/message', async (req, res) => {
  const session = await getSession()
  const nonce = generateNonce()
  session.nonce = nonce
  await session.save()

  const message = new SiweMessage({
    domain: 'example.com',
    address: req.query.address,
    statement: 'Sign in with Ethereum.',
    uri: 'https://example.com',
    version: '1',
    chainId: 1,
    nonce,
    issuedAt: new Date().toISOString(),
    expirationTime: new Date(Date.now() + 5 * 60 * 1000).toISOString(),
  })

  res.json({ message: message.prepareMessage() })
})
```

An alternative is letting the client construct the message but having the server assert all parameters during verification. The [Quickstart](/docs/quickstart/) uses this approach: the frontend builds the message, and the backend verifies domain and nonce. Both approaches are valid as long as the server verifies the parameters it cares about.

## Signature Verification

### EOA vs. Smart Contract Wallets

For an ordinary externally owned account (EOA), a server can recover the signer’s address offline. Recovery cannot tell you whether the account has since changed its signing rules.

**Configuring RPC enables contract checks. It doesn’t require them.** In [TypeScript 4.2.2](/docs/smart-accounts#versions-reviewed), `verify()` accepts a matching ECDSA signature before calling the wallet. If recovery fails or gives a different address, the library tries the configured wallet adapter.

Configure a trusted RPC endpoint for the chain your server expects.

```typescript
import { configure, createConfig } from '@signinwithethereum/siwe'

const rpcUrl = process.env.ETH_RPC_URL
if (!rpcUrl) throw new Error('Missing Ethereum RPC endpoint')
configure(await createConfig(rpcUrl))
```

If your app requires a deployed wallet’s approval at a particular block, enforce that policy before issuing a session. Detect [ERC-6492 wrappers](/docs/smart-accounts#erc-6492-accounts-that-do-not-exist-yet) first. Require a direct [ERC-1271](https://eips.ethereum.org/EIPS/eip-1271) check with the original inner proof. [Simulating a preparation call](/docs/pqai-tests#wrapped-proofs) can make a signature pass even when the wallet would reject it at that block.

Use the same block for the account code and signature checks. Where supported, [EIP-1898](https://eips.ethereum.org/EIPS/eip-1898) lets you specify the block hash and require it to be canonical. Reject the sign-in if the wallet refuses. If a required check is unavailable, let the user retry while the challenge is valid and withhold access.

Test a fresh challenge signed by the original key after a wallet changes its rules. Confirm that your app checks the wallet and honors its decision. [Delegation and key retirement](/pqai#verification-profile) have different effects on the original key.

### Strict Mode

Strict mode requires the expected `uri` and `chainId` in addition to `domain` and `nonce`. It leaves the signature verification order unchanged.

```typescript
const result = await message.verify(
  {
    signature,
    domain: 'example.com',
    nonce: expectedNonce,
    uri: 'https://example.com',
    chainId: 1,
  },
  { strict: true },
)
```

## Session Management

A SIWE signature authenticates a sign-in. Your app decides what the session unlocks. Review permissions such as creating API keys, managing balances and changing payout addresses. Require fresh authentication and check authorization separately for sensitive actions.

When a wallet removes a signer or withdraws an approval, [revoke affected sessions](/docs/sessions#revocation) that no longer meet your policy. If you can’t reliably detect changes, shorten session lifetimes and recheck the account’s current rules before sensitive actions.

**Recommendations**:

- **Encrypt sessions**: use a library like [iron-session](https://github.com/vvo/iron-session) that encrypts cookie values. Without encryption, a user can forge their session cookie and impersonate any address.
- **Use `httpOnly` and `secure` cookie flags**: prevents JavaScript access and ensures cookies are only sent over HTTPS.
- **Set `sameSite`**: use `lax` or `strict` to prevent CSRF attacks.
- **Use a strong session secret**: at least 32 characters, loaded from environment variables, never hardcoded.
- **Implement session expiration**: sessions should not last indefinitely.

```typescript
export const sessionOptions: SessionOptions = {
  password: process.env.SESSION_SECRET!, // ≥ 32 characters
  cookieName: 'siwe-session',
  cookieOptions: {
    secure: process.env.NODE_ENV === 'production',
    httpOnly: true,
    sameSite: 'lax' as const,
  },
}
```

## Rate Limiting

Authentication endpoints are abuse targets. Rate-limit both nonce generation and verification endpoints to prevent:

- **Nonce exhaustion**: flooding `/api/nonce` to fill up server-side nonce storage.
- **Brute-force attempts**: repeatedly submitting signatures against the verification endpoint.
- **Resource consumption**: EIP-1271 verification makes onchain RPC calls, which are more expensive than pure cryptographic checks.

## HTTPS

Always serve SIWE applications over HTTPS. Without TLS:

- An attacker can intercept the signed message and signature in transit, then submit them to your server (even with nonce protection, the attacker can race the legitimate request).
- The `domain` field loses its security value since DNS can be spoofed without HTTPS.
- Session cookies can be intercepted even with `httpOnly` set.

## Common Attack Patterns

| Attack | What happens | Mitigation |
|--------|-------------|------------|
| **Replay** | Attacker resubmits a previously signed message | Single-use nonces, `expirationTime` |
| **Phishing** | User signs a message on a malicious domain | `domain` verification, wallet domain display |
| **Cross-chain replay** | Message signed for chain A is accepted on chain B | `chainId` verification |
| **Session forgery** | Attacker crafts a session cookie with a target address | Encrypted sessions (iron-session) |
| **Message tampering** | Client modifies message fields before signing | Server-side verification of all parameters |
| **Nonce prediction** | Attacker guesses the next nonce | Cryptographically secure nonce generation |

## Checklist

Before deploying to production:

- [ ] `domain` passed to `verify()` is a known value, not read from the message
- [ ] Nonces are generated server-side with `generateNonce()`
- [ ] The server consumes each unexpired nonce atomically after verification
- [ ] Unused nonces expire after a few minutes
- [ ] The server checks the message deadline again after waiting for a wallet check
- [ ] Session cookies use `httpOnly`, `secure`, and `sameSite` flags
- [ ] Session secret is at least 32 characters, from an environment variable
- [ ] Sessions are encrypted (not just signed)
- [ ] Required wallet checks run on the expected chain and stop sign-in on rejection or RPC failure
- [ ] Tests cover fresh signatures and existing sessions after a key change
- [ ] Authentication endpoints are rate-limited
- [ ] Application is served over HTTPS
- [ ] `NEXT_PUBLIC_DOMAIN` is set when behind a reverse proxy
