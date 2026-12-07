export const sections:Record<string,[string[],string[][]]>={
  "overview|Atividades": [
    [
      "Atividade",
      "Departamento",
      "Responsável",
      "Horário",
      "Status"
    ],
    [
      [
        "Reserva de jet ski",
        "Aluguel",
        "Equipe demo",
        "10:42",
        "Confirmado"
      ],
      [
        "Revisar ordem de serviço",
        "Manutenção",
        "Equipe demo",
        "09:30",
        "Em andamento"
      ],
      [
        "Novo cadastro",
        "CRM",
        "Equipe demo",
        "08:55",
        "Concluído"
      ]
    ]
  ],
  "marina|Serviços": [
    [
      "Serviço",
      "Categoria",
      "Periodicidade",
      "Equipe",
      "Status"
    ],
    [
      [
        "Apoio de atracação",
        "Operacional",
        "Sob demanda",
        "Equipe náutica",
        "Ativo"
      ],
      [
        "Inspeção demo",
        "Preventivo",
        "Programada",
        "Equipe técnica",
        "Ativo"
      ]
    ]
  ],
  "marina|Movimentações": [
    [
      "Movimento",
      "Embarcação",
      "Tipo",
      "Horário",
      "Status"
    ],
    [
      [
        "MOV-001",
        "PG-DEMO-01",
        "Entrada",
        "09:30",
        "Concluído"
      ],
      [
        "MOV-002",
        "PG-DEMO-02",
        "Saída",
        "15:00",
        "Agendado"
      ]
    ]
  ],
  "garage|Contratos": [
    [
      "Contrato",
      "Cliente",
      "Vaga",
      "Vigência",
      "Status"
    ],
    [
      [
        "CT-DEMO-001",
        "Cliente demo A",
        "A-01",
        "12/2026",
        "Ativo"
      ],
      [
        "CT-DEMO-003",
        "Cliente demo B",
        "B-03",
        "12/2026",
        "Ativo"
      ]
    ]
  ],
  "garage|Entradas e saídas": [
    [
      "Registro",
      "Vaga",
      "Movimento",
      "Horário",
      "Status"
    ],
    [
      [
        "G-001",
        "A-01",
        "Entrada",
        "09:00",
        "Concluído"
      ],
      [
        "G-002",
        "B-03",
        "Saída",
        "15:00",
        "Agendado"
      ]
    ]
  ],
  "care|Checklists": [
    [
      "Checklist",
      "Embarcação",
      "Itens concluídos",
      "Responsável",
      "Status"
    ],
    [
      [
        "Inspeção visual",
        "PG-DEMO-01",
        "3/5",
        "Equipe demo",
        "Em andamento"
      ],
      [
        "Limpeza",
        "PG-DEMO-02",
        "5/5",
        "Equipe demo",
        "Concluído"
      ]
    ]
  ],
  "care|Embarcações atendidas": [
    [
      "Embarcação",
      "Plano",
      "Último serviço",
      "Responsável",
      "Status"
    ],
    [
      [
        "PG-DEMO-01",
        "Plano demo semanal",
        "06/12",
        "Equipe A",
        "Ativo"
      ],
      [
        "PG-DEMO-02",
        "Plano demo mensal",
        "01/12",
        "Equipe B",
        "Ativo"
      ]
    ]
  ],
  "vessels|Documentação": [
    [
      "Documento",
      "Embarcação",
      "Vencimento",
      "Tipo",
      "Status"
    ],
    [
      [
        "Registro demo",
        "PG-DEMO-01",
        "31/12/2026",
        "Registro",
        "Em revisão"
      ],
      [
        "Seguro demo",
        "PG-DEMO-02",
        "15/12/2026",
        "Seguro",
        "A vencer"
      ]
    ]
  ],
  "vessels|Histórico": [
    [
      "Evento",
      "Embarcação",
      "Data",
      "Responsável",
      "Status"
    ],
    [
      [
        "Inspeção",
        "PG-DEMO-01",
        "07/12",
        "Equipe demo",
        "Concluído"
      ],
      [
        "Revisão",
        "PG-DEMO-03",
        "06/12",
        "Equipe demo",
        "Manutenção"
      ]
    ]
  ],
  "rental|Reservas": [
    [
      "Reserva",
      "Recurso",
      "Cliente",
      "Horário",
      "Status"
    ],
    [
      [
        "#RJ071226001",
        "Jet demo 02",
        "Cliente demo A",
        "10:00",
        "Confirmado"
      ],
      [
        "#RL071226001",
        "Lancha demo 01",
        "Cliente demo B",
        "15:00",
        "Bloqueado"
      ]
    ]
  ],
  "rental|Tarifas": [
    [
      "Tarifa",
      "Serviço",
      "Unidade",
      "Preço demo",
      "Status"
    ],
    [
      [
        "Regular",
        "Lancha",
        "Hora",
        "R$ 480",
        "Rascunho"
      ],
      [
        "Regular",
        "Jet ski",
        "Hora",
        "R$ 250",
        "Rascunho"
      ]
    ]
  ],
  "vesselSales|Interessados": [
    [
      "Lead",
      "Embarcação",
      "Origem",
      "Contato",
      "Status"
    ],
    [
      [
        "Lead demo A",
        "Lancha Demo 04",
        "Instagram",
        "Comercial",
        "Novo"
      ],
      [
        "Lead demo B",
        "Jet Demo 05",
        "WhatsApp",
        "Comercial",
        "Em negociação"
      ]
    ]
  ],
  "vesselSales|Propostas": [
    [
      "Proposta",
      "Embarcação",
      "Cliente",
      "Valor demo",
      "Status"
    ],
    [
      [
        "VE-001",
        "Lancha Demo 04",
        "Cliente demo A",
        "R$ 180 mil",
        "Proposta enviada"
      ],
      [
        "VE-002",
        "Jet Demo 05",
        "Cliente demo B",
        "R$ 72 mil",
        "Em negociação"
      ]
    ]
  ],
  "hotel|Reservas": [
    [
      "Reserva",
      "Acomodação",
      "Hóspede",
      "Período",
      "Status"
    ],
    [
      [
        "#RP071226001",
        "Quarto demo 01",
        "Cliente demo A",
        "07–09/12",
        "Confirmado"
      ],
      [
        "#RP081226001",
        "Quarto demo 04",
        "Cliente demo B",
        "08–10/12",
        "Aguardando pagamento"
      ]
    ]
  ],
  "events|Espaços": [
    [
      "Espaço",
      "Tipo",
      "Capacidade demo",
      "Disponibilidade",
      "Status"
    ],
    [
      [
        "Espaço demo A",
        "Externo",
        "80 pessoas",
        "Sob consulta",
        "Ativo"
      ],
      [
        "Espaço demo B",
        "Privativo",
        "30 pessoas",
        "Sob consulta",
        "Ativo"
      ]
    ]
  ],
  "events|Pacotes": [
    [
      "Pacote",
      "Categoria",
      "Itens",
      "Preço demo",
      "Status"
    ],
    [
      [
        "Pacote demonstrativo A",
        "Corporativo",
        "Espaço + apoio",
        "Sob consulta",
        "Rascunho"
      ],
      [
        "Pacote demonstrativo B",
        "Social",
        "Espaço + decoração",
        "Sob consulta",
        "Rascunho"
      ]
    ]
  ],
  "events|Fornecedores de eventos": [
    [
      "Fornecedor",
      "Especialidade",
      "Contato",
      "Avaliação demo",
      "Status"
    ],
    [
      [
        "Fornecedor demo A",
        "Decoração",
        "Interno",
        "4,8",
        "Ativo"
      ],
      [
        "Fornecedor demo B",
        "Sonorização",
        "Interno",
        "4,6",
        "Ativo"
      ]
    ]
  ],
  "license|Parceiros credenciados": [
    [
      "Parceiro",
      "Categoria",
      "Contato",
      "Comissão demo",
      "Status"
    ],
    [
      [
        "Parceiro demo 01",
        "Arrais-Amador",
        "Interno",
        "15%",
        "Em análise"
      ],
      [
        "Parceiro demo 02",
        "Motonauta",
        "Interno",
        "10%",
        "Em análise"
      ]
    ]
  ],
  "license|Repasses": [
    [
      "Repasse",
      "Solicitação",
      "Parceiro",
      "Valor demo",
      "Status"
    ],
    [
      [
        "REP-001",
        "HN-DEMO-002",
        "Parceiro demo 02",
        "R$ 540",
        "Pendente"
      ],
      [
        "REP-002",
        "HN-DEMO-003",
        "Parceiro demo 01",
        "R$ 640",
        "Pago"
      ]
    ]
  ],
  "accounting|Integração contábil": [
    [
      "Conexão",
      "Sistema",
      "Escopo",
      "Sincronização",
      "Status"
    ],
    [
      [
        "Contabilidade externa",
        "A definir",
        "Fiscal",
        "—",
        "Pendente"
      ],
      [
        "Exportação mensal",
        "ERP",
        "Lançamentos",
        "—",
        "Pendente"
      ]
    ]
  ],
  "accounting|Exportações": [
    [
      "Arquivo",
      "Competência",
      "Formato",
      "Solicitante",
      "Status"
    ],
    [
      [
        "Lançamentos demo",
        "12/2026",
        "CSV",
        "Financeiro",
        "Disponível"
      ],
      [
        "Documentos demo",
        "11/2026",
        "CSV",
        "Contabilidade",
        "Disponível"
      ]
    ]
  ],
  "purchases|Cotações": [
    [
      "Cotação",
      "Item",
      "Fornecedor",
      "Valor demo",
      "Status"
    ],
    [
      [
        "COT-001",
        "Insumos",
        "Fornecedor demo A",
        "R$ 980",
        "Em análise"
      ],
      [
        "COT-002",
        "Manutenção",
        "Fornecedor demo B",
        "R$ 860",
        "Pendente"
      ]
    ]
  ],
  "purchases|Aprovações": [
    [
      "Pedido",
      "Solicitante",
      "Valor demo",
      "Aprovador",
      "Status"
    ],
    [
      [
        "PC-DEMO-001",
        "Estoque",
        "R$ 1.240",
        "Gerente",
        "Aprovação"
      ],
      [
        "PC-DEMO-004",
        "Manutenção",
        "R$ 2.180",
        "Financeiro",
        "Pendente"
      ]
    ]
  ],
  "stock|Movimentações": [
    [
      "Movimento",
      "Item",
      "Tipo",
      "Quantidade demo",
      "Status"
    ],
    [
      [
        "EST-001",
        "Insumo limpeza",
        "Entrada",
        "+12",
        "Concluído"
      ],
      [
        "EST-002",
        "Bebidas",
        "Saída",
        "-6",
        "Concluído"
      ]
    ]
  ],
  "stock|Inventário": [
    [
      "Contagem",
      "Local",
      "Itens",
      "Divergências demo",
      "Status"
    ],
    [
      [
        "INV-001",
        "Almoxarifado",
        "32",
        "2",
        "Em andamento"
      ],
      [
        "INV-002",
        "Laté 28",
        "48",
        "0",
        "Concluído"
      ]
    ]
  ],
  "stock|Alertas de estoque": [
    [
      "Item",
      "Local",
      "Saldo demo",
      "Mínimo demo",
      "Status"
    ],
    [
      [
        "Combustível",
        "Marina",
        "80 L",
        "100 L",
        "Estoque baixo"
      ],
      [
        "Material manutenção",
        "Almoxarifado",
        "0",
        "5",
        "Esgotado"
      ]
    ]
  ],
  "suppliers|Contratos": [
    [
      "Contrato",
      "Fornecedor",
      "Categoria",
      "Vencimento",
      "Status"
    ],
    [
      [
        "FOR-001",
        "Fornecedor demo A",
        "Insumos",
        "31/12",
        "Ativo"
      ],
      [
        "FOR-002",
        "Fornecedor demo B",
        "Manutenção",
        "15/12",
        "A vencer"
      ]
    ]
  ],
  "suppliers|Avaliações": [
    [
      "Fornecedor",
      "Qualidade demo",
      "Prazo demo",
      "Avaliação demo",
      "Status"
    ],
    [
      [
        "Fornecedor demo A",
        "4,8",
        "4,6",
        "4,7",
        "Ativo"
      ],
      [
        "Fornecedor demo B",
        "4,5",
        "4,3",
        "4,4",
        "Em análise"
      ]
    ]
  ],
  "partners|Acordos": [
    [
      "Acordo",
      "Parceiro",
      "Escopo",
      "Vigência",
      "Status"
    ],
    [
      [
        "AC-001",
        "Parceiro demo 01",
        "Habilitação",
        "12/2026",
        "Ativo"
      ],
      [
        "AC-002",
        "Parceiro demo 02",
        "Eventos",
        "A validar",
        "Rascunho"
      ]
    ]
  ],
  "partners|Comissões": [
    [
      "Comissão",
      "Parceiro",
      "Referência",
      "Valor demo",
      "Status"
    ],
    [
      [
        "COM-001",
        "Parceiro demo 01",
        "HN-DEMO-001",
        "R$ 180",
        "Pendente"
      ],
      [
        "COM-002",
        "Parceiro demo 02",
        "Evento demo",
        "R$ 250",
        "Pago"
      ]
    ]
  ],
  "hr|Escalas": [
    [
      "Turno",
      "Departamento",
      "Colaborador",
      "Horário demo",
      "Status"
    ],
    [
      [
        "Turno A",
        "Marina",
        "Equipe demo A",
        "09:00–17:00",
        "Agendado"
      ],
      [
        "Turno B",
        "Laté 28",
        "Equipe demo B",
        "11:00–19:00",
        "Agendado"
      ]
    ]
  ],
  "hr|Ponto e presença": [
    [
      "Registro",
      "Colaborador",
      "Entrada",
      "Saída",
      "Status"
    ],
    [
      [
        "PT-001",
        "Colaborador demo A",
        "09:00",
        "—",
        "Em turno"
      ],
      [
        "PT-002",
        "Colaborador demo B",
        "09:15",
        "17:00",
        "Concluído"
      ]
    ]
  ],
  "hr|Treinamentos": [
    [
      "Treinamento",
      "Departamento",
      "Data",
      "Participantes demo",
      "Status"
    ],
    [
      [
        "Atendimento",
        "Comercial",
        "10/12",
        "8",
        "Agendado"
      ],
      [
        "Segurança operacional",
        "Marina",
        "12/12",
        "12",
        "Agendado"
      ]
    ]
  ],
  "marketing|Segmentação": [
    [
      "Segmento",
      "Canal",
      "Público demo",
      "Critério",
      "Status"
    ],
    [
      [
        "Recorrentes",
        "WhatsApp",
        "48",
        "Opt-in",
        "Rascunho"
      ],
      [
        "Turismo",
        "Instagram",
        "124",
        "Interesse",
        "Rascunho"
      ]
    ]
  ],
  "marketing|Automações": [
    [
      "Automação",
      "Gatilho",
      "Canal",
      "Envios demo",
      "Status"
    ],
    [
      [
        "Pós-visita",
        "Visita encerrada",
        "WhatsApp futuro",
        "0",
        "Rascunho"
      ],
      [
        "Reativação",
        "Inatividade",
        "E-mail",
        "0",
        "Rascunho"
      ]
    ]
  ],
  "tasks|Recorrências": [
    [
      "Tarefa",
      "Frequência",
      "Departamento",
      "Próxima data",
      "Status"
    ],
    [
      [
        "Conferir equipamentos",
        "Semanal",
        "Marina",
        "08/12",
        "Agendado"
      ],
      [
        "Inventário",
        "Mensal",
        "Estoque",
        "31/12",
        "Agendado"
      ]
    ]
  ],
  "orders|Em execução": [
    [
      "Ordem",
      "Atividade",
      "Responsável",
      "Prazo",
      "Status"
    ],
    [
      [
        "OS-DEMO-002",
        "Limpeza",
        "Equipe demo",
        "07/12",
        "Em andamento"
      ]
    ]
  ],
  "orders|Histórico": [
    [
      "Ordem",
      "Atividade",
      "Responsável",
      "Conclusão",
      "Status"
    ],
    [
      [
        "OS-DEMO-003",
        "Revisão",
        "Equipe demo",
        "06/12",
        "Concluído"
      ]
    ]
  ],
  "assets|Localização": [
    [
      "Ativo",
      "Local",
      "Responsável",
      "Última conferência",
      "Status"
    ],
    [
      [
        "PAT-001",
        "Marina",
        "Equipe A",
        "07/12",
        "Ativo"
      ],
      [
        "PAT-002",
        "Laté 28",
        "Equipe B",
        "06/12",
        "Ativo"
      ]
    ]
  ],
  "assets|Movimentações": [
    [
      "Movimento",
      "Ativo",
      "Origem",
      "Destino",
      "Status"
    ],
    [
      [
        "MOV-001",
        "PAT-003",
        "Almoxarifado",
        "Manutenção",
        "Concluído"
      ]
    ]
  ],
  "maintenance|Chamados": [
    [
      "Chamado",
      "Equipamento",
      "Prioridade",
      "Responsável",
      "Status"
    ],
    [
      [
        "MAN-001",
        "Equipamento demo 02",
        "Alta",
        "Equipe demo",
        "Em andamento"
      ],
      [
        "MAN-002",
        "Sistema demo 03",
        "Normal",
        "Equipe demo",
        "Aberto"
      ]
    ]
  ],
  "maintenance|Histórico": [
    [
      "Serviço",
      "Equipamento",
      "Data",
      "Responsável",
      "Status"
    ],
    [
      [
        "Revisão preventiva",
        "Motor demo 01",
        "01/12",
        "Equipe demo",
        "Concluído"
      ]
    ]
  ],
  "documents|Contratos": [
    [
      "Contrato",
      "Categoria",
      "Contraparte",
      "Vencimento",
      "Status"
    ],
    [
      [
        "CT-DEMO-001",
        "Garagem",
        "Cliente demo A",
        "31/12",
        "Assinado"
      ],
      [
        "CT-DEMO-002",
        "Serviço",
        "Cliente demo B",
        "15/12",
        "Rascunho"
      ]
    ]
  ],
  "documents|Assinaturas": [
    [
      "Solicitação",
      "Documento",
      "Signatário",
      "Prazo",
      "Status"
    ],
    [
      [
        "ASS-001",
        "Contrato demo",
        "Cliente demo A",
        "12/12",
        "Pendente"
      ],
      [
        "ASS-002",
        "Termo demo",
        "Cliente demo B",
        "10/12",
        "Assinado"
      ]
    ]
  ],
  "settings|Notificações": [
    [
      "Regra",
      "Canal",
      "Evento",
      "Escopo",
      "Status"
    ],
    [
      [
        "Nova reserva",
        "Interno",
        "booking.created",
        "Operações",
        "Ativo"
      ],
      [
        "Estoque baixo",
        "Interno",
        "inventory.low",
        "Estoque",
        "Ativo"
      ]
    ]
  ],
  "audit|Acessos": [
    [
      "Evento",
      "Ator",
      "Recurso",
      "Horário",
      "Status"
    ],
    [
      [
        "Login demo",
        "Gerente demo",
        "ERP",
        "09:15",
        "Sucesso"
      ],
      [
        "Tentativa demo",
        "Operador demo",
        "Configurações",
        "09:02",
        "Bloqueado"
      ]
    ]
  ],
  "audit|Alterações": [
    [
      "Alteração",
      "Ator",
      "Recurso",
      "Horário",
      "Status"
    ],
    [
      [
        "Edição demo",
        "Operador demo",
        "CRM",
        "10:42",
        "Sucesso"
      ],
      [
        "Atualização demo",
        "Gerente demo",
        "Reserva",
        "10:16",
        "Sucesso"
      ]
    ]
  ]
};
