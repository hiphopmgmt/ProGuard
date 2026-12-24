import test from 'node:test';
import assert from 'node:assert/strict';
import {MOCK_PIX_CODE,movePayment,paymentBadge} from '../apps/web/lib/payment-order.mjs';

test('payment order moves a method and badges the first as primary',()=>{
 assert.deepEqual(movePayment(['pix','debit','credit','boleto'],3,0),['boleto','pix','debit','credit']);
 assert.equal(paymentBadge(0),'Primário');
 assert.equal(paymentBadge(1),'Secundário');
 assert.equal(paymentBadge(3),'Secundário');
 assert.match(MOCK_PIX_CODE,/MOCK/);
});
