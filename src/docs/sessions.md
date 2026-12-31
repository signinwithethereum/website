---
title: Sessions
description: How to start a session after a SIWE sign-in, consume a nonce once and revoke access when a wallet changes keys.
---

# Sessions

SIWE verifies a sign-in. Your app decides how long the user stays signed in.
That distinction matters when a [smart wallet](/docs/smart-accounts) changes
its keys. The wallet might reject a signature today that it accepted yesterday.
The session you issued yesterday may still work.

::: warning
Use a fresh challenge for each sign-in. Verify the response, consume the nonce
once and issue a session. Never accept the same signed message as a credential
on subsequent requests.
:::

## Issuing a session

You have three realistic options.

| | Where it lives | Revocable | Good for |
| --- | --- | --- | --- |
| Encrypted cookie | Cookie, contents opaque to the client | Yes, if you keep server state; otherwise only by expiry | Server-rendered apps, same-origin APIs |
| Opaque bearer token | Client storage, looked up server-side | Yes, immediately | Native apps, cross-origin APIs |
| JWT | Client storage or cookie, self-describing | No, not without a denylist | Multi-service backends that need stateless checks |

**Encrypted cookies** are the default worth reaching for. The browser attaches
the cookie automatically, `httpOnly` keeps JavaScript away from it, and an
encrypted payload cannot be forged or read by the client. The quickstart uses
[iron-session](https://github.com/vvo/iron-session). This example adds a
server-side [nonce store](#nonce-storage). Implement `consumeNonce` so it returns
true only for the first request to claim an unexpired nonce. Cap its
lifetime at the server’s sign-in deadline. If your app
requires [wallet approval](/docs/smart-accounts#versions-reviewed), check it
before consuming the nonce. A successful `verify()` can mean only that the
recovered address matched.

```typescript
if (!session.nonce) throw new Error('Missing sign-in challenge')
const { data } = await siweMessage.verify({
  signature,
  domain: expectedDomain,
  uri: expectedUri,
  chainId: expectedChainId,
  nonce: session.nonce,
})
// Complete any required account checks before claiming the nonce
if (!(await consumeNonce(session.nonce))) throw new Error('Challenge used or expired')

session.address = data.address
session.chainId = data.chainId
session.nonce = undefined
await session.save()
```

::: tip
Encrypted, not merely signed. A signed cookie is tamper-evident but readable; an
encrypted one is neither readable nor forgeable. Since the payload here is
someone's Ethereum address, the difference is a privacy question as well as a
security one.
:::

**Opaque bearer tokens** are the right answer when there is no cookie jar, a
mobile client, a CLI, a cross-origin API. Issue a random identifier, store the
session server-side keyed by it, and let the client send it in an
`Authorization` header. You get instant revocation because the state is yours.

**JWTs** buy stateless verification across services and pay for it with
revocation. A JWT is valid until it expires, whatever you decide in the
meantime. If you want both, keep access tokens short (minutes) and pair them
with a refresh token you can revoke, or maintain a denylist of live token ids,
which is server state again and most of the way back to option two.

Whatever you choose, put a real address in it and nothing more than you need.
The session should carry the verified address, the chain id, and an issue time.
It should not carry the message or the signature.

## `Expiration Time` is not your session lifetime

The message’s `Expiration Time` sets the deadline for a new sign-in. Check
that the message and nonce are still valid when you issue the session,
especially after waiting for a wallet check. The session can have its own
lifetime based on what it unlocks.

Some wallets approve each message hash onchain. In our [local timing tests](/docs/pqai-tests#login-deadline),
the app required approval at both the latest and finalized blocks. When we
modeled approval becoming final after the login deadline, the user couldn’t
sign in. A fresh nonce changed the hash and started the wait again. Test
your deadlines with the wallets and chains you support.

```typescript
const message = new SiweMessage({
  // ...
  issuedAt: new Date().toISOString(),
  expirationTime: new Date(Date.now() + 10 * 60 * 1000).toISOString(), // sign-in deadline
})

// the session, set after verification succeeds
session.ttl = 60 * 60 * 24 * 7
```

Setting `Expiration Time` a week out to "keep the user signed in" does not keep
anyone signed in. It only widens the window in which a captured signature is
still worth replaying.

## Nonce storage

Generate a fresh nonce on the server with `generateNonce()`. Bind it to the
pending sign-in and let it expire after a few minutes. Reject the sign-in if
the expected nonce is missing or differs from the signed one.

Consider two requests arriving with the same signed message and the same
cookie. Both can pass verification before either receives an updated cookie.
Clearing the cookie alone can’t enforce single use.

After verification, consume the nonce in one atomic operation on the server.
Only the request that succeeds may create a session.

- **Redis.** Set a unique key with an expiry when issuing the nonce. On
  verification, require [`DEL`](https://redis.io/docs/latest/commands/del/) on
  that key to return `1`.
- **Database.** Delete the matching unexpired row and require exactly one
  deleted row. Schedule cleanup of expired rows.

Rate-limit the endpoint that issues nonces. Without a limit, anyone can fill
whatever store you chose.

## Revocation

On sign-out, invalidate the session on the server and clear the browser
cookie. A copied cookie can still work until expiry if the server keeps no
revocation state.

When a wallet removes a signer, [the validity of a sign-in can change](https://eips.ethereum.org/EIPS/eip-4361#session-invalidation).
Check affected sessions for that address and chain. A wallet can
[retain an approval after rotation](/docs/pqai-tests#safe-approvals) or
withdraw it without changing signers. Revoke sessions that lose the
approval your policy requires. If a required recheck is unavailable, block
access until you can complete it.

A successful recheck can let an existing session continue until its original
deadline. It doesn’t establish fresh user intent or make the nonce reusable.
If you can’t reliably detect changes, keep sessions short and ask for
[fresh authentication](#re-authentication) before sensitive actions.

Beyond a single sign-out, decide up front how you would:

- **End every session for one address.** Keep a per-address `sessionsValidAfter`
  timestamp and reject sessions issued before it. One write invalidates all of
  them.
- **End every session everywhere.** Rotate the session secret. Cheap, blunt, and
  worth having as an option before you need it.

If you went with JWTs, both of these need the denylist mentioned above. Plan for
it while you are choosing, not afterwards.

## Re-authentication

A session says who someone is. It does not say they are still at the keyboard.
For operations where that matters, changing a payout address, deleting an
account, signing off on something expensive, ask for a fresh signature.

Issue a new challenge for the session’s address and chain. Verify it under
the account’s current rules. Use the statement to explain why the app is
asking for another sign-in. Check permission for the operation separately
and limit how long the fresh sign-in counts.

This is a step up in privilege, not a new session. Do not reissue the session
cookie on the back of it.

## When the user switches accounts

Wallets let people change the selected account at any time, and the page usually
finds out from an event rather than a reload. Your session still holds the
previous address, and that is correct, it reflects who signed in.

Decide what the switch means and be consistent about it:

- **Treat it as a sign-out.** Simplest and safest. The session no longer matches
  the wallet, so end it and offer sign-in for the new account.
- **Treat it as a new sign-in.** Keep the old session until a new signature
  verifies, then swap. Better for apps where switching accounts is routine.

What not to do is keep serving the old session's data under the new address, or
switch the session's address without a signature from that address. Neither has
been authenticated.

```typescript
useEffect(() => {
  if (!address || !session?.address) return
  if (address.toLowerCase() !== session.address.toLowerCase()) {
    signOut() // or: start a fresh sign-in for `address`
  }
}, [address, session?.address])
```

Compare addresses case-insensitively, or checksum both sides first. Two
different casings of the same address are the same account, and a strict `!==`
will sign people out for no reason.

A chain switch is a smaller version of the same question. If your app only
operates on the chain the session was established for, either re-authenticate or
tell the user to switch back; do not silently treat a mainnet sign-in as
authority on another network.

## Also read

- [Security considerations](/docs/security-considerations): the verification parameters, cookie flags, rate limits and the pre-deployment checklist.
- [The message](/docs/message): the nonce and timestamp rules the message itself has to satisfy.
- [Backend](/docs/quickstart/backend): a working nonce, verify and session implementation.
