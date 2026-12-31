---
title: Backend
description: 'The backend of the SIWE quickstart: the nonce and verify routes, encrypted sessions, and what verify() actually checks.'
---

# Backend

This page walks through the API routes and server-side configuration in the [quickstart repo](https://github.com/signinwithethereum/siwe-quickstart). All paths are relative to the repo root.

## Session Configuration

**`lib/session.ts`**: configures [iron-session](https://github.com/vvo/iron-session) for encrypted cookie-based sessions.

iron-session wraps Next.js's `cookies()` API with encryption so users can't forge their session cookie. The session stores three fields:

```typescript
export interface SessionData {
  nonce?: string    // pending SIWE nonce
  address?: string  // verified Ethereum address
  chainId?: number  // chain used during sign-in
}
```

Cookies are `httpOnly` and `secure` in production (HTTPS only).

## SIWE Configuration

**`lib/siwe.ts`**: configures the SIWE library with an Ethereum RPC connection.

```typescript
import { configure, createConfig } from '@signinwithethereum/siwe'

configure(
  await createConfig(process.env.ETH_RPC_URL || 'https://eth.llamarpc.com'),
)
```

The RPC connection lets the library ask a smart wallet to verify a signature.
In [TypeScript 4.2.2](/docs/smart-accounts#versions-reviewed), a matching
ECDSA signature succeeds before that call. If your app requires approval by
the wallet’s current code, [check for that approval](/docs/security-considerations#signature-verification)
before creating the session.

This module is imported for its side effect (`import '@/lib/siwe'`) by routes that call `verify()`.

## API Routes

The app has four routes. Together they implement a nonce-based authentication flow.

### `GET /api/nonce`

**`app/api/nonce/route.ts`**: generates a random nonce using the SIWE library and stores it in the session. The frontend includes this nonce in the SIWE message, and the server checks it during verification to prevent replay attacks.

### `POST /api/verify`

**`app/api/verify/route.ts`**: the core authentication endpoint. Receives a signed SIWE message, verifies it, and creates a session.

```typescript
if (!session.nonce) throw new Error('Missing sign-in challenge')
const siweMessage = parseSignedSiwe(message)
const { data } = await siweMessage.verify({
  signature,
  domain: process.env.NEXT_PUBLIC_DOMAIN ?? new URL(request.url).host,
  nonce: session.nonce,
})

// Store verified identity in session
session.address = data.address
session.chainId = data.chainId
session.nonce = undefined  // clear the pending nonce in this browser
await session.save()
```

The quickstart’s [`parseSignedSiwe` helper](https://github.com/signinwithethereum/siwe-quickstart/blob/4025f33db99f4b0c9da3df7535148e474e8c8e25/lib/signed-siwe.ts)
checks that parsing and serializing the signed text preserves it exactly.
In production, set the expected domain,
URI and chain ID from trusted server configuration. Confirm that the RPC
endpoint serves the [expected chain](/docs/pqai-tests#cross-chain).
Use [server-side nonce storage](/docs/sessions#nonce-storage) to prevent two
concurrent requests from creating sessions with the same challenge.

### `GET /api/me`

**`app/api/me/route.ts`**: returns the current user's address and chain ID from the session, or 401 if not authenticated.

### `POST /api/logout`

**`app/api/logout/route.ts`**: destroys the session.

## What `verify()` Checks

When you call `siweMessage.verify()`, the library validates:

1. **Expected fields.** The library compares the domain, nonce, URI and chain ID you supply with the signed values. The example passes only the domain and nonce.
2. **Time bounds.** It checks `expirationTime` and `notBefore` when present.
3. **Signature.** It accepts a matching recovered address. If recovery fails or the address differs, it tries the configured wallet adapter.

If any check fails, `verify()` throws a `SiweError` with a typed error:

```typescript
import { SiweError, SiweErrorType } from '@signinwithethereum/siwe'

try {
  await siweMessage.verify({ signature, domain, nonce })
} catch (error) {
  if (error instanceof SiweError) {
    // error.type is one of:
    //   EXPIRED_MESSAGE, NONCE_MISMATCH, INVALID_SIGNATURE, ...
  }
}
```

## Production Tips

::: tip
For production deployments, review the full [Security Considerations](/docs/security-considerations) guide. Key recommendations:

- **Use a strong session secret**: at least 32 characters, loaded from environment variables
- **Use a dedicated RPC provider**: public RPCs have rate limits; use Alchemy, Infura, or similar
- **Set short nonce expiry**: nonces should expire after a few minutes
- **Rate-limit** the `/api/nonce` and `/api/verify` endpoints
- **Set `NEXT_PUBLIC_DOMAIN`**: explicitly set the expected domain for verification when behind a reverse proxy
:::

## Next Steps

- [TypeScript Library Reference](/docs/libraries/typescript): full API documentation including configuration options
- [Security Considerations](/docs/security-considerations): comprehensive security guide
- [OIDC Provider](/docs/oidc-provider/): use SIWE as an OpenID Connect identity provider
