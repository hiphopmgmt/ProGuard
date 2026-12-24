export const PAYMENT_METHODS=[
 {id:'pix',label:'Pix'},
 {id:'debit',label:'Débito'},
 {id:'credit',label:'Crédito'},
 {id:'boleto',label:'Boleto'}
];

export function movePayment(order,from,to){
 if(!Array.isArray(order)||from===to||from<0||to<0||from>=order.length||to>=order.length)return order;
 const next=order.slice();
 const [item]=next.splice(from,1);
 next.splice(to,0,item);
 return next;
}

export function paymentBadge(index){
 return index===0?'Primário':'Secundário';
}

export const MOCK_PIX_CODE='00020126580014BR.GOV.BCB.PIX0136mock-proguard-mensalidade52040000530398654041.005802BR5913PROGUARD DEMO6009FORTALEZA62070503***6304MOCK';
