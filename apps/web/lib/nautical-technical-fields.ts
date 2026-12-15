export type TechnicalField={key:string;label:string;kind:string;options:string[];section:string};
export const technicalFields:TechnicalField[]=[
 {
  "key": "vessel_type",
  "label": "Tipo de embarcação",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "manufacturer",
  "label": "Fabricante / estaleiro",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "model",
  "label": "Modelo",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "build_year",
  "label": "Ano de construção",
  "kind": "year",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "model_year",
  "label": "Ano-modelo",
  "kind": "year",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "hull_number",
  "label": "Número do casco (HIN/CIN, quando existente)",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "hull_color",
  "label": "Cor do casco",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "flag",
  "label": "Bandeira",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "regulatory_regime",
  "label": "Enquadramento normativo",
  "kind": "select",
  "options": [
   "NORMAM-211 — Esporte e recreio",
   "NORMAM-212 — Moto aquática",
   "NORMAM-202 — Navegação interior comercial",
   "NORMAM-201 — Mar aberto comercial",
   "Outro / a confirmar"
  ],
  "section": "Identificação e classificação"
 },
 {
  "key": "navigation_area",
  "label": "Área de navegação autorizada (conforme documento)",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "activity",
  "label": "Atividade / serviço autorizado",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "official_status",
  "label": "Situação cadastral informada",
  "kind": "select",
  "options": [
   "A confirmar",
   "Inscrita",
   "Em processo de inscrição",
   "Desativada",
   "Cancelada",
   "Dispensada conforme norma aplicável"
  ],
  "section": "Identificação e classificação"
 },
 {
  "key": "jurisdiction",
  "label": "Capitania / Delegacia / Agência",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "registration_date",
  "label": "Data de inscrição",
  "kind": "date",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "tm_number",
  "label": "Registro no Tribunal Marítimo (se aplicável)",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "imo_number",
  "label": "Número IMO (se aplicável)",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "call_sign",
  "label": "Indicativo de chamada / IRIN",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "mmsi",
  "label": "MMSI (se aplicável)",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "keel_date",
  "label": "Batimento da quilha",
  "kind": "date",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "construction_launch",
  "label": "Data de lançamento original",
  "kind": "date",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "construction_country",
  "label": "País de construção",
  "kind": "text",
  "options": [],
  "section": "Identificação e classificação"
 },
 {
  "key": "length_m",
  "label": "Comprimento total (m)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "beam_m",
  "label": "Boca (m)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "height_m",
  "label": "Altura (m)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "depth_m",
  "label": "Pontal (m)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "draft_m",
  "label": "Calado (m)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "hull_material",
  "label": "Material do casco",
  "kind": "text",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "superstructure_material",
  "label": "Material da superestrutura",
  "kind": "text",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "hull_shape",
  "label": "Tipo / configuração do casco",
  "kind": "text",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "gross_tonnage",
  "label": "Arqueação bruta (AB)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "net_tonnage",
  "label": "Arqueação líquida (AL)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "tonnage_method",
  "label": "Método de arqueação informado",
  "kind": "text",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "displacement_kg",
  "label": "Deslocamento / peso declarado (kg)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "max_load_kg",
  "label": "Carga máxima (kg)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "passenger_limit",
  "label": "Passageiros autorizados",
  "kind": "integer",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "crew_limit",
  "label": "Tripulação prevista / autorizada",
  "kind": "integer",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "cabins",
  "label": "Cabines",
  "kind": "integer",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "water_tank_l",
  "label": "Tanque de água (L)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "fuel_tank_l",
  "label": "Capacidade total de combustível (L)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "secondary_fuel",
  "label": "Combustível secundário",
  "kind": "text",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "secondary_tank_l",
  "label": "Tanque secundário (L)",
  "kind": "decimal",
  "options": [],
  "section": "Dimensões, casco e capacidade"
 },
 {
  "key": "propulsion",
  "label": "Tipo de propulsão",
  "kind": "text",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "engine_count",
  "label": "Quantidade de motores propulsores",
  "kind": "integer",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "total_power_kw",
  "label": "Potência total de propulsão (kW)",
  "kind": "decimal",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "primary_fuel",
  "label": "Combustível principal",
  "kind": "text",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "max_power_hp",
  "label": "Motorização máxima declarada (HP)",
  "kind": "decimal",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "bow_thrusters",
  "label": "Propulsores laterais a vante",
  "kind": "integer",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "mid_thrusters",
  "label": "Propulsores laterais a meia-nau",
  "kind": "integer",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "stern_thrusters",
  "label": "Propulsores laterais a ré",
  "kind": "integer",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "static_pull_t",
  "label": "Tração estática (t), se aplicável",
  "kind": "decimal",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "transmission",
  "label": "Transmissão / rabeta / eixo",
  "kind": "text",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "battery",
  "label": "Baterias e sistema elétrico",
  "kind": "text",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "generator",
  "label": "Gerador / equipamentos auxiliares",
  "kind": "text",
  "options": [],
  "section": "Propulsão e sistemas"
 },
 {
  "key": "motor_1_type",
  "label": "Tipo / posição (popa, centro, etc.)",
  "kind": "text",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_brand",
  "label": "Marca",
  "kind": "text",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_model",
  "label": "Modelo",
  "kind": "text",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_serial",
  "label": "Número de série",
  "kind": "text",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_year",
  "label": "Ano",
  "kind": "year",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_power_hp",
  "label": "Potência (HP)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_power_kw",
  "label": "Potência (kW)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_fuel",
  "label": "Combustível",
  "kind": "text",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_hours",
  "label": "Horímetro (h)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_last_service",
  "label": "Última revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_next_service",
  "label": "Próxima revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_next_hours",
  "label": "Próxima revisão (horímetro)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_1_ownership",
  "label": "Prova de propriedade do motor — referência",
  "kind": "text",
  "options": [],
  "section": "Motor 1"
 },
 {
  "key": "motor_2_type",
  "label": "Tipo / posição (popa, centro, etc.)",
  "kind": "text",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_brand",
  "label": "Marca",
  "kind": "text",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_model",
  "label": "Modelo",
  "kind": "text",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_serial",
  "label": "Número de série",
  "kind": "text",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_year",
  "label": "Ano",
  "kind": "year",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_power_hp",
  "label": "Potência (HP)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_power_kw",
  "label": "Potência (kW)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_fuel",
  "label": "Combustível",
  "kind": "text",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_hours",
  "label": "Horímetro (h)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_last_service",
  "label": "Última revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_next_service",
  "label": "Próxima revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_next_hours",
  "label": "Próxima revisão (horímetro)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_2_ownership",
  "label": "Prova de propriedade do motor — referência",
  "kind": "text",
  "options": [],
  "section": "Motor 2"
 },
 {
  "key": "motor_3_type",
  "label": "Tipo / posição (popa, centro, etc.)",
  "kind": "text",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_brand",
  "label": "Marca",
  "kind": "text",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_model",
  "label": "Modelo",
  "kind": "text",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_serial",
  "label": "Número de série",
  "kind": "text",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_year",
  "label": "Ano",
  "kind": "year",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_power_hp",
  "label": "Potência (HP)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_power_kw",
  "label": "Potência (kW)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_fuel",
  "label": "Combustível",
  "kind": "text",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_hours",
  "label": "Horímetro (h)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_last_service",
  "label": "Última revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_next_service",
  "label": "Próxima revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_next_hours",
  "label": "Próxima revisão (horímetro)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_3_ownership",
  "label": "Prova de propriedade do motor — referência",
  "kind": "text",
  "options": [],
  "section": "Motor 3"
 },
 {
  "key": "motor_4_type",
  "label": "Tipo / posição (popa, centro, etc.)",
  "kind": "text",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_brand",
  "label": "Marca",
  "kind": "text",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_model",
  "label": "Modelo",
  "kind": "text",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_serial",
  "label": "Número de série",
  "kind": "text",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_year",
  "label": "Ano",
  "kind": "year",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_power_hp",
  "label": "Potência (HP)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_power_kw",
  "label": "Potência (kW)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_fuel",
  "label": "Combustível",
  "kind": "text",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_hours",
  "label": "Horímetro (h)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_last_service",
  "label": "Última revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_next_service",
  "label": "Próxima revisão",
  "kind": "date",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_next_hours",
  "label": "Próxima revisão (horímetro)",
  "kind": "decimal",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "motor_4_ownership",
  "label": "Prova de propriedade do motor — referência",
  "kind": "text",
  "options": [],
  "section": "Motor 4"
 },
 {
  "key": "title_kind",
  "label": "Documento de inscrição / registro",
  "kind": "select",
  "options": [
   "TIE",
   "TIEM (documento anterior)",
   "PRPM",
   "Outro / a confirmar"
  ],
  "section": "Documentação e certificação"
 },
 {
  "key": "title_number",
  "label": "Número do título / documento",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "title_issue",
  "label": "Emissão do título",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "title_expiry",
  "label": "Validade do título, quando aplicável",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "bade_reference",
  "label": "BADE / BSADE / BDMOTO — protocolo ou referência",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "ownership_evidence",
  "label": "Prova de propriedade — referência (NF, escritura etc.)",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "purchase_date",
  "label": "Data de aquisição",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "construction_license",
  "label": "Licença de construção (LC/LCEC), se aplicável",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "construction_responsibility",
  "label": "Termo de responsabilidade / referência",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "classification_society",
  "label": "Sociedade classificadora / certificadora",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "csn_number",
  "label": "Certificado de Segurança da Navegação (CSN), se aplicável",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "csn_expiry",
  "label": "Validade do CSN",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "crew_certificate",
  "label": "Cartão de Tripulação de Segurança (CTS), se aplicável",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "crew_certificate_expiry",
  "label": "Validade do CTS, quando aplicável",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "radio_license",
  "label": "Licença da estação / documento de rádio",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "radio_expiry",
  "label": "Validade da licença de rádio",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "insurance_company",
  "label": "Seguradora",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "insurance_policy",
  "label": "Apólice / referência",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "insurance_expiry",
  "label": "Validade da apólice",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "dpem_reference",
  "label": "DPEM — referência, quando aplicável",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "dpem_expiry",
  "label": "Validade informada do DPEM",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "mortgage",
  "label": "Hipoteca / ônus declarado",
  "kind": "select",
  "options": [
   "Sim",
   "Não",
   "A confirmar"
  ],
  "section": "Documentação e certificação"
 },
 {
  "key": "last_survey",
  "label": "Última vistoria registrada",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "next_survey",
  "label": "Próxima vistoria prevista",
  "kind": "date",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "document_reference",
  "label": "Referências de documentos no ERP",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "local_restrictions",
  "label": "Restrições / observações da autoridade marítima",
  "kind": "text",
  "options": [],
  "section": "Documentação e certificação"
 },
 {
  "key": "lifejackets_adult",
  "label": "Coletes salva-vidas adultos — quantidade",
  "kind": "integer",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "lifejackets_child",
  "label": "Coletes infantis — quantidade",
  "kind": "integer",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "lifejackets_class",
  "label": "Classe / homologação dos coletes",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "lifejackets_expiry",
  "label": "Validade dos coletes",
  "kind": "date",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "lifebuoys",
  "label": "Boias circulares — quantidade",
  "kind": "integer",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "liferafts",
  "label": "Balsas / equipamentos de abandono",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "extinguishers",
  "label": "Extintores — quantidade / classe",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "extinguishers_expiry",
  "label": "Próxima revisão dos extintores",
  "kind": "date",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "bilge_pump",
  "label": "Bombas de porão / esgotamento",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "anchor_gear",
  "label": "Âncora, cabos e amarras",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "navigation_lights",
  "label": "Luzes de navegação",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "sound_signals",
  "label": "Sinais sonoros",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "visual_signals",
  "label": "Sinalização visual / pirotécnicos",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "signals_expiry",
  "label": "Validade informada dos sinalizadores",
  "kind": "date",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "gps",
  "label": "GPS / GNSS",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "radar",
  "label": "Radar",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "depth_sounder",
  "label": "Ecobatímetro",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "ais",
  "label": "AIS",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "radio",
  "label": "Rádio VHF/HF/UHF / DSC",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "gmdss",
  "label": "GMDSS / comunicações satelitais",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "epirb",
  "label": "EPIRB / equipamentos de emergência",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "first_aid",
  "label": "Kit primeiros socorros",
  "kind": "text",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "safety_check_date",
  "label": "Última conferência de equipamentos",
  "kind": "date",
  "options": [],
  "section": "Equipamentos e salvatagem"
 },
 {
  "key": "storage_slot",
  "label": "Vaga / box / posição na garagem",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "berth_block",
  "label": "Bloco na marina",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "garage_plan",
  "label": "Plano de garagem (jet ski)",
  "kind": "select",
  "options": ["Avulso — R$ 600,00 por mês", "Anual — R$ 420,00 por mês"],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "fuel_request",
  "label": "Abastecimento solicitado",
  "kind": "select",
  "options": ["Não", "Solicitado"],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "storage_type",
  "label": "Modalidade de guarda",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "trailer_plate",
  "label": "Placa / identificação do reboque",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "trailer_capacity_kg",
  "label": "Capacidade do reboque (kg)",
  "kind": "decimal",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "trailer_document",
  "label": "Documento do reboque — referência",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "lifting_points",
  "label": "Pontos de içamento / instruções do fabricante",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "handling_notes",
  "label": "Cuidados de movimentação",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "last_maintenance",
  "label": "Última revisão geral",
  "kind": "date",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "next_maintenance",
  "label": "Próxima revisão programada",
  "kind": "date",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "last_wash",
  "label": "Última lavagem",
  "kind": "date",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "last_hull_check",
  "label": "Última inspeção do casco",
  "kind": "date",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "last_battery_check",
  "label": "Última verificação de bateria",
  "kind": "date",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "warranty_expiry",
  "label": "Validade da garantia",
  "kind": "date",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "technical_assistance",
  "label": "Assistência técnica / oficina",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 },
 {
  "key": "equipment_notes",
  "label": "Acessórios, avarias e observações técnicas",
  "kind": "text",
  "options": [],
  "section": "Guarda, manutenção e operação interna"
 }
];
export const technicalSections=[...new Set(technicalFields.map(f=>f.section))];

// Placement class for garagem. Keep identical to proguard_private.garage_class.
// Jet is an exact folded label. "Sem jet ski" stays unknown, not jet. Null is never boat or other.
const GARAGE_FOLD_FROM='áàâãäåéèêëíìîïóòôõöúùûüýÿçñ';
const GARAGE_FOLD_TO='aaaaaaeeeeiiiiooooouuuuyycn';
const GARAGE_JET=new Set(['jet ski','jetski','moto aquatica','motoaquatica','pwc','personal watercraft','personal water craft']);
const GARAGE_CAT=/(^| )(catamara|catamaran)( |$)/;
const GARAGE_BOAT=/(^| )(lancha|barco|bote|iate|yacht|escuna|veleiro|sailboat|speedboat|boat)( |$)/;
const GARAGE_OTHER=/(^| )(caiaque|kayak|canoe|canoa|pedalinho|banana)( |$)/;
export type GarageClass='jet'|'boat'|'catamaran'|'other';
export function garageFold(value:unknown){
 let text=String(value??'').toLowerCase();
 let folded='';
 for(const char of text){const at=GARAGE_FOLD_FROM.indexOf(char);folded+=at>=0?GARAGE_FOLD_TO[at]:char;}
 return folded.replace(/[^a-z0-9]+/g,' ').trim();
}
export function vesselClass(type:unknown):GarageClass|null{
 const text=garageFold(type);
 if(!text)return null;
 if(GARAGE_JET.has(text))return 'jet';
 if(GARAGE_CAT.test(text))return 'catamaran';
 if(GARAGE_BOAT.test(text))return 'boat';
 if(GARAGE_OTHER.test(text))return 'other';
 return null;
}
export const GARAGE_JET_ONLY='Incompatible berth: blocks A and B accept only a positively identified jet ski';
