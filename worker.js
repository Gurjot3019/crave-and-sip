/**
 * Crave & Sip WhatsApp order thank-you Worker
 *
 * Required Worker secrets:
 *   WHATSAPP_TOKEN       Meta Cloud API access token
 *   PHONE_NUMBER_ID      WhatsApp Cloud API phone-number ID
 * Optional variables:
 *   GRAPH_API_VERSION    e.g. vXX.X (set to a currently supported Meta version)
 *   WHATSAPP_TEMPLATE_NAME    approved template name; default: order_thank_you
 *   WHATSAPP_TEMPLATE_LANGUAGE default: en
 *   CORS_ORIGIN          exact GitHub Pages origin
 */
export default {
  async fetch(request, env) {
    const origin = request.headers.get("Origin") || "";
    const allowedOrigin = env.CORS_ORIGIN || "https://gurjot3019.github.io";

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders(origin, allowedOrigin) });
    }
    if (origin !== allowedOrigin) {
      return json({ error: "Origin not allowed" }, 403, origin, allowedOrigin);
    }
    if (request.method !== "POST") {
      return json({ error: "Method not allowed" }, 405, origin, allowedOrigin);
    }
    if (!env.WHATSAPP_TOKEN || !env.PHONE_NUMBER_ID || !env.GRAPH_API_VERSION) {
      return json({ error: "WhatsApp API is not configured" }, 503, origin, allowedOrigin);
    }

    let body;
    try {
      body = await request.json();
    } catch {
      return json({ error: "Invalid JSON" }, 400, origin, allowedOrigin);
    }

    const customer = String(body.customer || "").trim().slice(0, 80);
    const phone = String(body.phone || "").replace(/\D/g, "");
    if (!body.consent) return json({ error: "Customer consent is required" }, 400, origin, allowedOrigin);
    if (!customer || phone.length < 11 || phone.length > 15) {
      return json({ error: "Customer name or WhatsApp number is invalid" }, 400, origin, allowedOrigin);
    }

    const templateName = env.WHATSAPP_TEMPLATE_NAME || "order_thank_you";
    const languageCode = env.WHATSAPP_TEMPLATE_LANGUAGE || "en";
    const endpoint = `https://graph.facebook.com/${env.GRAPH_API_VERSION}/${env.PHONE_NUMBER_ID}/messages`;

    try {
      const apiResponse = await fetch(endpoint, {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${env.WHATSAPP_TOKEN}`,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          messaging_product: "whatsapp",
          recipient_type: "individual",
          to: phone,
          type: "template",
          template: {
            name: templateName,
            language: { code: languageCode }
          }
        })
      });
      const result = await apiResponse.json();
      if (!apiResponse.ok) {
        return json({ error: "WhatsApp provider rejected the message", details: result }, 502, origin, allowedOrigin);
      }
      return json({ ok: true, message: "Thank-you template accepted by WhatsApp" }, 200, origin, allowedOrigin);
    } catch {
      return json({ error: "Could not reach WhatsApp API" }, 502, origin, allowedOrigin);
    }
  }
};

function corsHeaders(origin, allowedOrigin) {
  return {
    "Access-Control-Allow-Origin": origin === allowedOrigin ? allowedOrigin : "null",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
    "Vary": "Origin"
  };
}
function json(data, status, origin, allowedOrigin) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", ...corsHeaders(origin, allowedOrigin) }
  });
}
