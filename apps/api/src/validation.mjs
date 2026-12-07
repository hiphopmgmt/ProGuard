export function validateCustomer(input) {
 if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Invalid payload');
 const allowed=['name','email','phone','department_id'];
 if(Object.keys(input).some(k=>!allowed.includes(k)))throw new Error('Unknown field');
 const name=typeof input.name==='string'?input.name.trim():'';
 if(input.email!=null&&typeof input.email!=='string')throw new Error('Invalid email');
 const email=typeof input.email==='string'?input.email.trim():'';
 if(input.phone!=null&&typeof input.phone!=='string')throw new Error('Invalid phone');
 const phone=typeof input.phone==='string'?input.phone.trim():'';
 const dept=input.department_id;
 if(name.length<2||name.length>150)throw new Error('Invalid name');
 if(email&&(email.length>254||!/^([^\s@]+)@[^\s@]+\.[^\s@]+$/.test(email)))throw new Error('Invalid email');
 if(phone&&(phone.length>30||!/^\+?[0-9 ()-]{7,30}$/.test(phone)||phone.replace(/\D/g,'').length<7))throw new Error('Invalid phone');
 if(!isUuid(dept))throw new Error('Invalid department');
 return {name,email:email||null,phone:phone||null,department_id:dept};
}
export function isUuid(value){return typeof value==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);}
