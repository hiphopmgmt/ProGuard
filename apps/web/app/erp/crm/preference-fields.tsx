'use client';

import {useState} from 'react';
import {controlled, fields, preferenceLabel} from '../../../lib/mary-customer.mjs';

export function PreferenceFields({canManage}:{canManage:boolean}) {
  const [field, setField] = useState('treatment');
  const options = Object.hasOwn(controlled, field) ? controlled[field] : null;
  return <>
    <label>Campo
      <select name="field" value={field} required onChange={event => setField(event.target.value)}>
        {Object.entries(fields).filter(([key]) => key !== 'vip' || canManage)
          .map(([key, label]) => <option key={key} value={key}>{label}</option>)}
      </select>
    </label>
    <label>Valor confirmado
      {options ? <select key={field} name="value" required defaultValue="">
        <option value="" disabled>Selecione uma opção</option>
        {options.map(value => <option value={value} key={value}>{preferenceLabel(field, value)}</option>)}
      </select> : <input key={field} name="value" required maxLength={240}/>}
    </label>
    {field === 'accessibility' && <p>Acessibilidade exige consentimento específico no ERP.</p>}
    {(field === 'format' || field === 'language') &&
      <p>Esta preferência fica disponível para a equipe. A Mary mantém o idioma e o formato atuais da conversa.</p>}
  </>;
}
