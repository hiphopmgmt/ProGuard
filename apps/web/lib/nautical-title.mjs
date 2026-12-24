const present=value=>value!==undefined&&value!==null&&String(value)!=='';
export const shown=value=>{
 const text=String(value);
 return /^\d{4}-\d{2}-\d{2}$/.test(text)?text.slice(8,10)+'/'+text.slice(5,7)+'/'+text.slice(0,4):/^\d+\.\d+$/.test(text)?text.replace('.',','):text;
};
const spec=[['Tipo','vessel_type'],['Fabricante','manufacturer'],['Modelo','model'],['Ano','build_year'],['Comprimento','length_m',' m'],['Boca','beam_m',' m'],['Arqueação bruta','gross_tonnage'],['Passageiros','passenger_limit'],['Tripulantes','crew_limit'],['Motores','engine_count'],['Propulsão','propulsion'],['Casco','hull_number'],['Material do casco','hull_material'],['Área de navegação','navigation_area'],['Atividade','activity'],['Enquadramento','regulatory_regime'],['Validade do título','title_expiry'],['Emissão','registration_date'],['Local de emissão','jurisdiction'],['Marca do motor 1','motor_1_brand'],['Potência do motor 1','motor_1_power_hp',' HP'],['Série do motor 1','motor_1_serial'],['Marca do motor 2','motor_2_brand'],['Série do motor 2','motor_2_serial'],['Marca do motor 3','motor_3_brand'],['Série do motor 3','motor_3_serial'],['Marca do motor 4','motor_4_brand'],['Série do motor 4','motor_4_serial']];
export function titleRows(vessel){
 const profile=vessel?.technical_profile??{};
 return spec.flatMap(([label,key,suffix])=>{
  const value=key==='passenger_limit'&&!present(profile.passenger_limit)?vessel?.capacity:profile[key];
  return present(value)?[[label,shown(value)+(suffix??'')]]:[];
 });
}
export function cardLines(vessel){
 const profile=vessel?.technical_profile??{};
 const identity=['vessel_type','manufacturer','model','build_year'].map(key=>profile[key]).filter(present).map(shown);
 const people=present(profile.passenger_limit)?shown(profile.passenger_limit)+' passageiros':vessel?.capacity!=null?vessel.capacity+' passageiros':'';
 const measure=[present(profile.length_m)?shown(profile.length_m)+' m':'',people,present(profile.engine_count)?shown(profile.engine_count)+(Number(profile.engine_count)===1?' motor':' motores'):''].filter(Boolean);
 return {identity,measure};
}
