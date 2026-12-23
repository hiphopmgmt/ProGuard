import {timingSafeEqual} from 'node:crypto';

export function sandboxConfig(env) {
  if (env.ASAAS_SANDBOX_ENABLED !== 'true' || env.ASAAS_SANDBOX_APPROVED !== 'true') return null;
  const key = env.ASAAS_SANDBOX_API_KEY;
  const token = env.ASAAS_SANDBOX_WEBHOOK_TOKEN;
  if (!/^\$aact_hmlg_\S{16,}$/.test(key) || !/^[!-~]{32,255}$/.test(token) || key === token) return null;
  return {key,token};
}

export function sandboxEvent(body,header,config) {
  if (typeof header !== 'string' || Buffer.byteLength(header) !== Buffer.byteLength(config.token)
    || !timingSafeEqual(Buffer.from(header),Buffer.from(config.token))) throw Error('Unauthorized');
  if (!body || typeof body.event !== 'string') throw Error('Missing event');
  if (!['PAYMENT_CONFIRMED','PAYMENT_RECEIVED','PAYMENT_REFUNDED','PAYMENT_PARTIALLY_REFUNDED',
    'PAYMENT_CHARGEBACK_REQUESTED','PAYMENT_DELETED','PAYMENT_RECEIVED_IN_CASH_UNDONE'].includes(body.event)) return null;
  if (typeof body.id !== 'string' || !/^evt_[A-Za-z0-9_-]{1,180}$/.test(body.id)
    || typeof body.payment?.id !== 'string' || !/^pay_[A-Za-z0-9_-]{1,100}$/.test(body.payment.id)) throw Error('Invalid identifiers');
  return {event:body.id,kind:body.event,payment:body.payment.id};
}

// Only the authenticated sandbox lookup supplies amount, status and ERP reference.
export async function sandboxEvidence(event,config,fetcher=fetch) {
  const response = await fetcher('https://api-sandbox.asaas.com/v3/payments/'+encodeURIComponent(event.payment),{
    method:'GET',redirect:'error',signal:AbortSignal.timeout(8000),
    headers:{access_token:config.key,'User-Agent':'ProGuard-ERP-Sandbox/1.0',Accept:'application/json'}
  });
  if (!response.ok) throw Error('Provider unavailable');
  const data=await response.json();
  if (data?.id !== event.payment || typeof data.externalReference !== 'string'
    || !/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(data.externalReference)
    || typeof data.status !== 'string' || !/^[A-Z_]{2,60}$/.test(data.status)
    || typeof data.value !== 'number' || !/^\d{1,11}(\.\d{1,2})?$/.test(String(data.value))
    || data.value<=0 || data.value>1e10 || (data.currency != null && data.currency!=='BRL')) throw Error('Invalid evidence');
  return {p_event:event.event,p_kind:event.kind,p_payment:event.payment,p_obligation:data.externalReference,
    p_amount:Math.round(data.value*100),p_status:data.deleted===true?'DELETED':data.status};
}
