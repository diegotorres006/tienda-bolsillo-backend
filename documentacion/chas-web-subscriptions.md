# CHAS web subscriptions

CHAS is an optional payment method for the existing web subscription checkout. Deuna and the native app keep their existing checkout behavior.

Apply migration 120 before deploying the backend. Configure the server with the CHAS variables from staging.example.env and keep CHAS_CHECKOUT_ENABLED=0 until the sandbox acceptance checks pass. Register POST /api/pagos/chas/webhook with the agreed api-key header. Run the backend with background workers enabled for reconciliation. Set NEXT_PUBLIC_CHAS_CHECKOUT_ENABLED=1 in the storefront build only after the backend is ready.

Verify one sandbox charge end to end, including a missing callback, a repeated callback and a second status enquiry. Confirm the token request shape (the client assumes a JSON body), order and amount fields, expiration and QR image, webhook authentication and the rate limit. Verify whether the bank app reads a QR from the same device; the checkout currently requires displaying it on another device if the user's app only supports camera scanning.

An UNKNOWN result without an order ID needs manual reconciliation with CHAS using the internal UUID; never create a second QR or release the attempt unless CHAS confirms whether a charge exists. The status worker retries pending orders with known IDs, including after QR expiration. A confirmed reversal is recorded; any change to the subscription must be reviewed separately. This change does not issue reversals itself.

To pause new charges, set CHAS_CHECKOUT_ENABLED=0 and remove the frontend option on the next build. Keep the server credentials, webhook and worker running for existing payments. Do not drop the migration while any attempt is unresolved.
