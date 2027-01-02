# Supporter licences

Tower is free. A supporter licence is optional and does not unlock features.

Tower has its own Paddle price, webhook, order storage and Worker. Never reuse the OpenCode Native price:
the previous Worker issues OCN1 licences and still handles earlier orders. The Tower Worker signs TWR1 files
with the key that installed versions trust. Trame supplies its code; Tower pins it alongside the desktop verifier.
Keep both receipt origins during the website move. Open sales only on a domain approved by Paddle.

Settings opens `https://tower.froment.software/pricing/`. The public site redirects its Tower pricing path to that page.
After checkout, the pricing page sends the buyer to `https://tower.froment.software/thanks/` to get the licence.
Keep the receipt page available while checkout is closed.

The site build leaves checkout closed by default. After Paddle approves the domain, set the Pages repository variable
`TOWER_CHECKOUT_ENABLED` to `true` for the next deployment.

Keep the local licence store and its paste and file commands. Tower checks existing licences offline.
It does not query the shop or the delivery service.
