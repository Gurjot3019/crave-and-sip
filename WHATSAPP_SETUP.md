# Crave & Sip — WhatsApp order thank-you setup

The GitHub Pages site is static. It cannot safely send WhatsApp messages by itself. The checkout now collects a customer WhatsApp number and an explicit opt-in, and still opens the order in the cafe's WhatsApp chat.

## What is already committed
- Customer WhatsApp number field at checkout.
- Separate opt-in checkbox for WhatsApp thank-you/confirmation messages.
- Customer number and consent status are included in the order message sent to the cafe.
- A Cloudflare Worker backend scaffold is in `worker.js`. The Meta access token is never stored in the website code.

## What still requires owner-side Meta/Cloudflare setup
1. Create/verify a Meta Business Portfolio and complete WhatsApp Cloud API onboarding. Because the existing number is in WhatsApp Business App and the owner wants to keep using it there, use an eligible official Business App Coexistence onboarding route. Do not register the number through a standard API flow unless Meta/provider explicitly confirms it will preserve app access.
2. Create and get approval for a WhatsApp message template named `order_thank_you`, language `en`, with no variables. Suggested body:  
   `Thank you for ordering from Crave & Sip! ❤️ We have received your order.`
3. Deploy `worker.js` as a Cloudflare Worker.
4. Add Worker secrets (never commit these): `WHATSAPP_TOKEN`, `PHONE_NUMBER_ID`.
5. Add Worker variables: `GRAPH_API_VERSION` (a currently supported Graph API version), `WHATSAPP_TEMPLATE_NAME=order_thank_you`, `WHATSAPP_TEMPLATE_LANGUAGE=en`, and `CORS_ORIGIN=https://gurjot3019.github.io`.
6. Set the deployed Worker URL in `index.html` as `ORDER_API_URL`, then commit the change.

## Important
- The automatic message is **not active** until Meta onboarding, template approval, Worker deployment, and endpoint configuration are complete.
- Only send messages to customers who explicitly opted in. Keep proof of consent and publish an appropriate privacy notice.
- Never put the Meta access token in `index.html`, GitHub Pages, screenshots, or chat.
- A normal WhatsApp personal account cannot directly act as a Cloud API sender. App + API on the same number depends on Meta/provider Coexistence eligibility and onboarding.
