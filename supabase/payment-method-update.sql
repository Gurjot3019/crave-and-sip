-- Crave & Sip: allow the checkout to pass the selected payment method safely.
-- Run this once in Supabase SQL Editor after deploying the matching website update.
CREATE OR REPLACE FUNCTION public.place_cafe_order(
  order_data jsonb,
  requested_payment_method text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  result_data jsonb;
  new_order_id uuid;
  safe_payment_method text;
BEGIN
  safe_payment_method := lower(trim(coalesce(requested_payment_method, '')));
  IF safe_payment_method NOT IN ('online', 'pay_at_cafe') THEN
    RAISE EXCEPTION 'Invalid payment method.';
  END IF;

  -- Reuse the existing trusted order-creation function, which validates menu
  -- prices, offers, table availability and inserts the order/items.
  result_data := public.place_cafe_order(order_data);

  IF coalesce((result_data->>'success')::boolean, false) IS NOT TRUE THEN
    RETURN result_data;
  END IF;

  new_order_id := (result_data->>'order_id')::uuid;
  UPDATE public.orders
     SET payment_method = safe_payment_method,
         payment_status = 'pending',
         updated_at = now()
   WHERE id = new_order_id;

  RETURN result_data;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.place_cafe_order(jsonb, text) TO anon, authenticated;
