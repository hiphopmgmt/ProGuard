// Synthetic fixtures for the visual review only. Never load or persist business data here.
export type Module = {id:string;title:string;icon:string;group:string;views:string[]};
export type Dataset = [string[],string[][],string[],string[]];
export const modules:Module[]=[
  {
    "id": "overview",
    "title": "Visão geral",
    "icon": "LayoutDashboard",
    "group": "Principal",
    "views": [
      "Visão executiva",
      "Indicadores",
      "Atividades"
    ]
  },
  {
    "id": "crm",
    "title": "CRM",
    "icon": "Users",
    "group": "Principal",
    "views": [
      "Clientes",
      "Leads",
      "Segmentos",
      "Relacionamento"
    ]
  },
  {
    "id": "sales",
    "title": "Vendas",
    "icon": "TrendingUp",
    "group": "Principal",
    "views": [
      "Pipeline",
      "Propostas",
      "Negociações",
      "Metas"
    ]
  },
  {
    "id": "bookings",
    "title": "Reservas",
    "icon": "CalendarCheck",
    "group": "Principal",
    "views": [
      "Todas as reservas",
      "Disponibilidade",
      "Bloqueios",
      "Lista de espera"
    ]
  },
  {
    "id": "calendar",
    "title": "Calendário",
    "icon": "CalendarDays",
    "group": "Principal",
    "views": [
      "Agenda geral",
      "Agenda por departamento"
    ]
  },
  {
    "id": "marina",
    "title": "Marina",
    "icon": "Anchor",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Serviços",
      "Movimentações"
    ]
  },
  {
    "id": "garage",
    "title": "Garagem Náutica",
    "icon": "Warehouse",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Vagas",
      "Contratos",
      "Entradas e saídas"
    ]
  },
  {
    "id": "care",
    "title": "Zeladoria Náutica",
    "icon": "Wrench",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Embarcações atendidas",
      "Checklists",
      "Serviços programados"
    ]
  },
  {
    "id": "vessels",
    "title": "Embarcações",
    "icon": "Ship",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Frota",
      "Documentação",
      "Histórico"
    ]
  },
  {
    "id": "rental",
    "title": "Aluguel de Embarcações",
    "icon": "Sailboat",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Catálogo",
      "Reservas",
      "Tarifas",
      "Disponibilidade"
    ]
  },
  {
    "id": "vesselSales",
    "title": "Venda de Embarcações",
    "icon": "KeyRound",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Catálogo de venda",
      "Interessados",
      "Propostas"
    ]
  },
  {
    "id": "restaurant",
    "title": "Restaurante Laté 28",
    "icon": "Utensils",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Mapa de mesas",
      "Reservas de mesa",
      "Cardápio",
      "Comandas",
      "Cozinha"
    ]
  },
  {
    "id": "hotel",
    "title": "Pousada",
    "icon": "BedDouble",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Acomodações",
      "Reservas",
      "Check-in e check-out",
      "Governança",
      "Tarifas"
    ]
  },
  {
    "id": "events",
    "title": "Eventos",
    "icon": "PartyPopper",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Eventos",
      "Espaços",
      "Pacotes",
      "Fornecedores de eventos"
    ]
  },
  {
    "id": "license",
    "title": "Habilitação Náutica",
    "icon": "FileCheck",
    "group": "Departamentos",
    "views": [
      "Visão operacional",
      "Solicitações",
      "Parceiros credenciados",
      "Repasses"
    ]
  },
  {
    "id": "finance",
    "title": "Financeiro",
    "icon": "Wallet",
    "group": "Gestão",
    "views": [
      "Visão financeira",
      "Contas a receber",
      "Contas a pagar",
      "Fluxo de caixa",
      "Conciliação",
      "Comissões",
      "Centro de custos",
      "Escanear documentos",
      "Central de documentos",
      "Fila de exceções",
      "Automações financeiras",
      "Aprovações",
      "Inteligência financeira",
      "Conciliação inteligente"
    ]
  },
  {
    "id": "accounting",
    "title": "Contabilidade",
    "icon": "Receipt",
    "group": "Gestão",
    "views": [
      "Documentos fiscais",
      "Integração contábil",
      "Exportações"
    ]
  },
  {
    "id": "purchases",
    "title": "Compras",
    "icon": "ShoppingCart",
    "group": "Gestão",
    "views": [
      "Pedidos de compra",
      "Cotações",
      "Aprovações"
    ]
  },
  {
    "id": "stock",
    "title": "Estoque",
    "icon": "Package",
    "group": "Gestão",
    "views": [
      "Produtos e insumos",
      "Movimentações",
      "Inventário",
      "Alertas de estoque"
    ]
  },
  {
    "id": "suppliers",
    "title": "Fornecedores",
    "icon": "Truck",
    "group": "Gestão",
    "views": [
      "Cadastro de fornecedores",
      "Contratos",
      "Avaliações"
    ]
  },
  {
    "id": "partners",
    "title": "Parceiros",
    "icon": "Handshake",
    "group": "Gestão",
    "views": [
      "Parceiros comerciais",
      "Acordos",
      "Comissões"
    ]
  },
  {
    "id": "hr",
    "title": "Recursos Humanos",
    "icon": "UserRound",
    "group": "Gestão",
    "views": [
      "Colaboradores",
      "Escalas",
      "Ponto e presença",
      "Treinamentos"
    ]
  },
  {
    "id": "marketing",
    "title": "Marketing",
    "icon": "Megaphone",
    "group": "Gestão",
    "views": [
      "Campanhas",
      "Segmentação",
      "Automações",
      "Desempenho"
    ]
  },
  {
    "id": "tasks",
    "title": "Tarefas",
    "icon": "ListTodo",
    "group": "Gestão",
    "views": [
      "Quadro de tarefas",
      "Minhas tarefas",
      "Recorrências"
    ]
  },
  {
    "id": "orders",
    "title": "Ordens de Serviço",
    "icon": "ClipboardList",
    "group": "Gestão",
    "views": [
      "Ordens abertas",
      "Em execução",
      "Histórico"
    ]
  },
  {
    "id": "assets",
    "title": "Patrimônio",
    "icon": "Boxes",
    "group": "Gestão",
    "views": [
      "Bens e ativos",
      "Localização",
      "Movimentações"
    ]
  },
  {
    "id": "maintenance",
    "title": "Manutenção",
    "icon": "Hammer",
    "group": "Gestão",
    "views": [
      "Plano preventivo",
      "Chamados",
      "Histórico"
    ]
  },
  {
    "id": "documents",
    "title": "Documentos e Contratos",
    "icon": "Files",
    "group": "Gestão",
    "views": [
      "Documentos",
      "Contratos",
      "Assinaturas"
    ]
  },
  {
    "id": "media",
    "title": "Biblioteca de Mídias",
    "icon": "Images",
    "group": "Gestão",
    "views": [
      "Todos os arquivos",
      "Fotos",
      "Vídeos",
      "Áudios"
    ]
  },
  {
    "id": "reports",
    "title": "Relatórios e BI",
    "icon": "ChartNoAxesColumn",
    "group": "Gestão",
    "views": [
      "Painel executivo",
      "Relatórios",
      "Análise por departamento"
    ]
  },
  {
    "id": "settings",
    "title": "Configurações",
    "icon": "Settings",
    "group": "Sistema",
    "views": [
      "Empresa",
      "Usuários e permissões",
      "Catálogo de serviços",
      "Regras operacionais",
      "Notificações"
    ]
  },
  {
    "id": "integrations",
    "title": "Integrações",
    "icon": "Plug",
    "group": "Sistema",
    "views": [
      "Conexões",
      "Webhooks",
      "Automações",
      "Central de automações"
    ]
  },
  {
    "id": "audit",
    "title": "Auditoria",
    "icon": "ShieldCheck",
    "group": "Sistema",
    "views": [
      "Registro de atividades",
      "Acessos",
      "Alterações"
    ]
  },
  {
    "id": "inbox",
    "title": "Inbox",
    "icon": "MessagesSquare",
    "group": "Acesso rápido",
    "views": [
      "Conversas",
      "Consultas #WPP"
    ]
  }
];
export const data:Record<string,Dataset>={
  "crm": [
    [
      "Nome",
      "Contato",
      "Departamento",
      "Último contato",
      "Status"
    ],
    [
      [
        "Marina Duarte (demo)",
        "cliente01@example.invalid",
        "Pousada",
        "Hoje",
        "Ativo"
      ],
      [
        "Rafael Costa (demo)",
        "cliente02@example.invalid",
        "Marina",
        "Ontem",
        "Ativo"
      ],
      [
        "Camila Rocha (demo)",
        "cliente03@example.invalid",
        "Eventos",
        "04/12/2026",
        "Novo"
      ],
      [
        "Lucas Mendes (demo)",
        "cliente04@example.invalid",
        "Aluguel",
        "03/12/2026",
        "Ativo"
      ]
    ],
    [
      "Clientes",
      "Novos leads",
      "Retenção",
      "Atendimentos"
    ],
    [
      "248",
      "32",
      "84%",
      "56"
    ]
  ],
  "sales": [
    [
      "Oportunidade",
      "Cliente",
      "Valor",
      "Responsável",
      "Status"
    ],
    [
      [
        "Passeio de lancha",
        "Cliente demo A",
        "R$ 2.400,00",
        "Comercial",
        "Novo"
      ],
      [
        "Evento corporativo",
        "Cliente demo B",
        "R$ 12.500,00",
        "Comercial",
        "Em negociação"
      ],
      [
        "Hospedagem de fim de semana",
        "Cliente demo C",
        "R$ 1.280,00",
        "Recepção",
        "Proposta enviada"
      ],
      [
        "Contrato de garagem",
        "Cliente demo D",
        "R$ 3.500,00",
        "Marina",
        "Ganho"
      ]
    ],
    [
      "Pipeline",
      "Propostas",
      "Conversão",
      "Ticket médio"
    ],
    [
      "R$ 48.600",
      "18",
      "32%",
      "R$ 2.700"
    ]
  ],
  "bookings": [
    [
      "Reserva",
      "Cliente",
      "Serviço",
      "Data / horário",
      "Status"
    ],
    [
      [
        "#RJ071226001",
        "Cliente demo A",
        "Jet ski",
        "07/12 · 10:00",
        "Confirmado"
      ],
      [
        "#RP071226001",
        "Cliente demo B",
        "Pousada",
        "07/12 · 14:00",
        "Aguardando pagamento"
      ],
      [
        "#RR071226001",
        "Cliente demo C",
        "Laté 28 · Mesa 04",
        "07/12 · 12:00",
        "Confirmado"
      ],
      [
        "#RL071226001",
        "Cliente demo D",
        "Lancha",
        "07/12 · 15:00",
        "Bloqueado"
      ]
    ],
    [
      "Reservas no mês",
      "Confirmadas",
      "Aguardando",
      "Ocupação"
    ],
    [
      "86",
      "64",
      "12",
      "74%"
    ]
  ],
  "calendar": [
    [
      "Compromisso",
      "Departamento",
      "Data",
      "Horário",
      "Status"
    ],
    [
      [
        "Passeio demonstrativo",
        "Aluguel",
        "07/12",
        "10:00",
        "Confirmado"
      ],
      [
        "Check-in demonstrativo",
        "Pousada",
        "07/12",
        "14:00",
        "Agendado"
      ],
      [
        "Mesa demonstrativa",
        "Laté 28",
        "07/12",
        "12:00",
        "Confirmado"
      ]
    ],
    [
      "Hoje",
      "Esta semana",
      "Reservas",
      "Bloqueios"
    ],
    [
      "8",
      "34",
      "29",
      "5"
    ]
  ],
  "marina": [
    [
      "Operação",
      "Embarcação",
      "Responsável",
      "Horário",
      "Status"
    ],
    [
      [
        "Entrada de embarcação",
        "PG-DEMO-01",
        "Equipe náutica",
        "09:30",
        "Concluído"
      ],
      [
        "Inspeção de rotina",
        "PG-DEMO-02",
        "Equipe náutica",
        "11:00",
        "Em andamento"
      ],
      [
        "Preparação de saída",
        "PG-DEMO-03",
        "Equipe náutica",
        "15:00",
        "Agendado"
      ]
    ],
    [
      "Embarcações",
      "Movimentações hoje",
      "Serviços ativos",
      "Pendências"
    ],
    [
      "36",
      "12",
      "8",
      "3"
    ]
  ],
  "garage": [
    [
      "Vaga",
      "Embarcação",
      "Contrato",
      "Tipo",
      "Status"
    ],
    [
      [
        "A-01",
        "PG-DEMO-01",
        "CT-DEMO-001",
        "Coberta",
        "Ocupado"
      ],
      [
        "A-02",
        "—",
        "—",
        "Coberta",
        "Disponível"
      ],
      [
        "B-03",
        "PG-DEMO-03",
        "CT-DEMO-003",
        "Descoberta",
        "Ocupado"
      ],
      [
        "B-04",
        "—",
        "—",
        "Descoberta",
        "Manutenção"
      ]
    ],
    [
      "Vagas",
      "Ocupadas",
      "Disponíveis",
      "Manutenção"
    ],
    [
      "48",
      "36",
      "10",
      "2"
    ]
  ],
  "care": [
    [
      "Serviço",
      "Embarcação",
      "Frequência",
      "Próxima execução",
      "Status"
    ],
    [
      [
        "Lavagem externa",
        "PG-DEMO-01",
        "Semanal",
        "08/12/2026",
        "Agendado"
      ],
      [
        "Inspeção elétrica",
        "PG-DEMO-02",
        "Mensal",
        "09/12/2026",
        "Pendente"
      ],
      [
        "Conservação de estofado",
        "PG-DEMO-03",
        "Quinzenal",
        "07/12/2026",
        "Concluído"
      ]
    ],
    [
      "Planos ativos",
      "Tarefas hoje",
      "Concluídas",
      "Atrasadas"
    ],
    [
      "24",
      "8",
      "6",
      "2"
    ]
  ],
  "vessels": [
    [
      "Embarcação",
      "Categoria",
      "Identificação",
      "Capacidade demo",
      "Status"
    ],
    [
      [
        "Lancha Demo 01",
        "Lancha",
        "PG-DEMO-01",
        "8 pessoas",
        "Disponível"
      ],
      [
        "Jet Demo 02",
        "Jet ski",
        "PG-DEMO-02",
        "2 pessoas",
        "Disponível"
      ],
      [
        "Catamarã Demo 03",
        "Catamarã",
        "PG-DEMO-03",
        "16 pessoas",
        "Manutenção"
      ]
    ],
    [
      "Frota",
      "Disponíveis",
      "Em operação",
      "Manutenção"
    ],
    [
      "12",
      "8",
      "2",
      "2"
    ]
  ],
  "rental": [
    [
      "Serviço",
      "Recurso",
      "Unidade",
      "Tarifa demo",
      "Status"
    ],
    [
      [
        "Passeio de lancha",
        "Lancha Demo 01",
        "Hora",
        "R$ 480,00",
        "Ativo"
      ],
      [
        "Jet ski",
        "Jet Demo 02",
        "Hora",
        "R$ 250,00",
        "Ativo"
      ],
      [
        "Catamarã",
        "Catamarã Demo 03",
        "Hora",
        "R$ 890,00",
        "Inativo"
      ]
    ],
    [
      "Serviços",
      "Reservas",
      "Receita demo",
      "Ocupação"
    ],
    [
      "8",
      "32",
      "R$ 18.400",
      "68%"
    ]
  ],
  "vesselSales": [
    [
      "Embarcação",
      "Categoria",
      "Valor demo",
      "Interessados",
      "Status"
    ],
    [
      [
        "Lancha Demo 04",
        "Lancha",
        "R$ 180.000",
        "4",
        "Disponível"
      ],
      [
        "Jet Demo 05",
        "Jet ski",
        "R$ 72.000",
        "2",
        "Em negociação"
      ],
      [
        "Lancha Demo 06",
        "Lancha",
        "R$ 220.000",
        "1",
        "Proposta enviada"
      ]
    ],
    [
      "Anúncios",
      "Interessados",
      "Propostas",
      "Volume demo"
    ],
    [
      "6",
      "14",
      "4",
      "R$ 472 mil"
    ]
  ],
  "restaurant": [
    [
      "Mesa",
      "Capacidade demo",
      "Comanda",
      "Horário",
      "Status"
    ],
    [
      [
        "Mesa 01",
        "4 lugares",
        "CMD-001",
        "12:00",
        "Ocupado"
      ],
      [
        "Mesa 02",
        "2 lugares",
        "—",
        "—",
        "Disponível"
      ],
      [
        "Mesa 03",
        "6 lugares",
        "RES-003",
        "13:00",
        "Reservado"
      ],
      [
        "Mesa 04",
        "4 lugares",
        "CMD-004",
        "12:15",
        "Ocupado"
      ]
    ],
    [
      "Mesas",
      "Ocupadas",
      "Comandas abertas",
      "Ticket médio demo"
    ],
    [
      "16",
      "9",
      "11",
      "R$ 148"
    ]
  ],
  "hotel": [
    [
      "Acomodação",
      "Categoria",
      "Hóspede",
      "Próximo check-in",
      "Status"
    ],
    [
      [
        "Quarto Demo 01",
        "Standard",
        "Cliente demo A",
        "07/12 · 14:00",
        "Reservado"
      ],
      [
        "Quarto Demo 02",
        "Suíte",
        "—",
        "—",
        "Disponível"
      ],
      [
        "Quarto Demo 03",
        "Standard",
        "—",
        "—",
        "Limpeza"
      ],
      [
        "Quarto Demo 04",
        "Suíte",
        "Cliente demo B",
        "08/12 · 14:00",
        "Ocupado"
      ]
    ],
    [
      "Acomodações",
      "Ocupação",
      "Check-ins hoje",
      "Governança"
    ],
    [
      "10",
      "70%",
      "3",
      "2"
    ]
  ],
  "events": [
    [
      "Evento",
      "Tipo",
      "Data",
      "Participantes demo",
      "Status"
    ],
    [
      [
        "Evento Demo Corporativo",
        "Corporativo",
        "12/12/2026",
        "40",
        "Confirmado"
      ],
      [
        "Celebração Demo",
        "Social",
        "19/12/2026",
        "60",
        "Em negociação"
      ],
      [
        "Encontro Demo",
        "Privativo",
        "22/12/2026",
        "25",
        "Proposta enviada"
      ]
    ],
    [
      "Eventos no mês",
      "Confirmados",
      "Em negociação",
      "Receita demo"
    ],
    [
      "8",
      "4",
      "3",
      "R$ 32 mil"
    ]
  ],
  "license": [
    [
      "Solicitação",
      "Cliente",
      "Categoria",
      "Parceiro",
      "Status"
    ],
    [
      [
        "HN-DEMO-001",
        "Cliente demo A",
        "Arrais-Amador",
        "Parceiro demo 01",
        "Documentação"
      ],
      [
        "HN-DEMO-002",
        "Cliente demo B",
        "Motonauta",
        "Parceiro demo 02",
        "Encaminhado"
      ],
      [
        "HN-DEMO-003",
        "Cliente demo C",
        "Arrais-Amador",
        "Parceiro demo 01",
        "Aguardando pagamento"
      ]
    ],
    [
      "Solicitações",
      "Encaminhadas",
      "Pendentes",
      "Comissão demo"
    ],
    [
      "18",
      "12",
      "6",
      "R$ 2.160"
    ]
  ],
  "finance": [
    [
      "Lançamento",
      "Categoria",
      "Vencimento",
      "Valor demo",
      "Status"
    ],
    [
      [
        "Reserva #RJ-demo",
        "Receita · Aluguel",
        "07/12/2026",
        "R$ 750,00",
        "Recebido"
      ],
      [
        "Fornecedor demo A",
        "Despesa · Operacional",
        "09/12/2026",
        "R$ 1.280,00",
        "Pendente"
      ],
      [
        "Hospedagem demo",
        "Receita · Pousada",
        "10/12/2026",
        "R$ 1.480,00",
        "Aguardando pagamento"
      ],
      [
        "Serviços demo",
        "Despesa · Manutenção",
        "05/12/2026",
        "R$ 340,00",
        "Pago"
      ]
    ],
    [
      "Receita bruta",
      "Despesas",
      "Saldo",
      "A receber"
    ],
    [
      "R$ 128.450",
      "R$ 42.800",
      "R$ 85.650",
      "R$ 24.320"
    ]
  ],
  "accounting": [
    [
      "Documento",
      "Competência",
      "Tipo",
      "Valor demo",
      "Status"
    ],
    [
      [
        "NF-DEMO-001",
        "12/2026",
        "Saída",
        "R$ 750,00",
        "Emitido"
      ],
      [
        "NF-DEMO-002",
        "12/2026",
        "Entrada",
        "R$ 1.280,00",
        "Pendente"
      ],
      [
        "REL-DEMO-001",
        "11/2026",
        "Relatório",
        "—",
        "Conciliado"
      ]
    ],
    [
      "Documentos",
      "Emitidos",
      "Pendentes",
      "Integração"
    ],
    [
      "42",
      "37",
      "5",
      "Demo"
    ]
  ],
  "purchases": [
    [
      "Pedido",
      "Fornecedor",
      "Categoria",
      "Total demo",
      "Status"
    ],
    [
      [
        "PC-DEMO-001",
        "Fornecedor demo A",
        "Insumos",
        "R$ 1.240",
        "Aprovação"
      ],
      [
        "PC-DEMO-002",
        "Fornecedor demo B",
        "Manutenção",
        "R$ 860",
        "Enviado"
      ],
      [
        "PC-DEMO-003",
        "Fornecedor demo C",
        "Restaurante",
        "R$ 2.460",
        "Recebido"
      ]
    ],
    [
      "Pedidos",
      "Em aprovação",
      "Recebidos",
      "Total demo"
    ],
    [
      "18",
      "5",
      "9",
      "R$ 18.620"
    ]
  ],
  "stock": [
    [
      "Item",
      "SKU",
      "Local",
      "Quantidade demo",
      "Status"
    ],
    [
      [
        "Insumo de limpeza demo",
        "INS-001",
        "Zeladoria",
        "24 un.",
        "Disponível"
      ],
      [
        "Combustível demo",
        "INS-002",
        "Marina",
        "80 L",
        "Estoque baixo"
      ],
      [
        "Bebidas demo",
        "INS-003",
        "Laté 28",
        "48 un.",
        "Disponível"
      ],
      [
        "Material de manutenção demo",
        "INS-004",
        "Almoxarifado",
        "0 un.",
        "Esgotado"
      ]
    ],
    [
      "SKUs",
      "Estoque baixo",
      "Esgotados",
      "Movimentações"
    ],
    [
      "126",
      "8",
      "3",
      "42"
    ]
  ],
  "suppliers": [
    [
      "Fornecedor",
      "Categoria",
      "Contato",
      "Última compra",
      "Status"
    ],
    [
      [
        "Fornecedor demo A",
        "Insumos",
        "fornecedor01@example.invalid",
        "05/12/2026",
        "Ativo"
      ],
      [
        "Fornecedor demo B",
        "Manutenção",
        "fornecedor02@example.invalid",
        "02/12/2026",
        "Ativo"
      ],
      [
        "Fornecedor demo C",
        "Alimentos",
        "fornecedor03@example.invalid",
        "01/12/2026",
        "Em análise"
      ]
    ],
    [
      "Fornecedores",
      "Ativos",
      "Contratos",
      "Avaliações"
    ],
    [
      "22",
      "19",
      "8",
      "12"
    ]
  ],
  "partners": [
    [
      "Parceiro",
      "Serviço",
      "Comissão demo",
      "Contato",
      "Status"
    ],
    [
      [
        "Parceiro demo 01",
        "Habilitação náutica",
        "15%",
        "parceiro01@example.invalid",
        "Ativo"
      ],
      [
        "Parceiro demo 02",
        "Eventos",
        "10%",
        "parceiro02@example.invalid",
        "Ativo"
      ],
      [
        "Parceiro demo 03",
        "Turismo",
        "A negociar",
        "parceiro03@example.invalid",
        "Em análise"
      ]
    ],
    [
      "Parceiros",
      "Ativos",
      "Indicações",
      "Comissões demo"
    ],
    [
      "12",
      "9",
      "28",
      "R$ 3.420"
    ]
  ],
  "hr": [
    [
      "Colaborador",
      "Departamento",
      "Cargo",
      "Escala demo",
      "Status"
    ],
    [
      [
        "Colaborador demo A",
        "Marina",
        "Operador",
        "09:00–17:00",
        "Ativo"
      ],
      [
        "Colaborador demo B",
        "Laté 28",
        "Atendimento",
        "09:00–17:00",
        "Ativo"
      ],
      [
        "Colaborador demo C",
        "Pousada",
        "Recepção",
        "09:00–17:00",
        "Folga"
      ]
    ],
    [
      "Colaboradores",
      "Em turno",
      "Folgas",
      "Treinamentos"
    ],
    [
      "28",
      "19",
      "4",
      "3"
    ]
  ],
  "marketing": [
    [
      "Campanha",
      "Canal",
      "Público",
      "Alcance demo",
      "Status"
    ],
    [
      [
        "Verão demo",
        "Instagram",
        "Turistas",
        "12.400",
        "Ativo"
      ],
      [
        "Fim de semana demo",
        "WhatsApp",
        "Clientes recorrentes",
        "320",
        "Rascunho"
      ],
      [
        "Eventos demo",
        "E-mail",
        "Empresas",
        "860",
        "Agendado"
      ]
    ],
    [
      "Campanhas",
      "Leads",
      "Conversão",
      "ROAS demo"
    ],
    [
      "8",
      "124",
      "6,4%",
      "4,2x"
    ]
  ],
  "tasks": [
    [
      "Tarefa",
      "Departamento",
      "Responsável",
      "Prazo",
      "Status"
    ],
    [
      [
        "Revisar inventário",
        "Estoque",
        "Equipe A",
        "07/12/2026",
        "A fazer"
      ],
      [
        "Conferir embarcação",
        "Marina",
        "Equipe B",
        "07/12/2026",
        "Em andamento"
      ],
      [
        "Preparar check-in",
        "Pousada",
        "Equipe C",
        "08/12/2026",
        "Concluído"
      ]
    ],
    [
      "Abertas",
      "Em andamento",
      "Concluídas",
      "Atrasadas"
    ],
    [
      "18",
      "7",
      "12",
      "2"
    ]
  ],
  "orders": [
    [
      "Ordem",
      "Serviço",
      "Responsável",
      "Prazo",
      "Status"
    ],
    [
      [
        "OS-DEMO-001",
        "Inspeção de motor",
        "Equipe náutica",
        "08/12/2026",
        "Aberto"
      ],
      [
        "OS-DEMO-002",
        "Limpeza de embarcação",
        "Zeladoria",
        "07/12/2026",
        "Em andamento"
      ],
      [
        "OS-DEMO-003",
        "Revisão de equipamento",
        "Manutenção",
        "06/12/2026",
        "Concluído"
      ]
    ],
    [
      "Ordens",
      "Abertas",
      "Em execução",
      "Concluídas"
    ],
    [
      "24",
      "6",
      "8",
      "10"
    ]
  ],
  "assets": [
    [
      "Ativo",
      "Código",
      "Departamento",
      "Valor demo",
      "Status"
    ],
    [
      [
        "Equipamento demo A",
        "PAT-001",
        "Marina",
        "R$ 12.000",
        "Ativo"
      ],
      [
        "Mobiliário demo B",
        "PAT-002",
        "Laté 28",
        "R$ 4.200",
        "Ativo"
      ],
      [
        "Ferramenta demo C",
        "PAT-003",
        "Manutenção",
        "R$ 1.800",
        "Manutenção"
      ]
    ],
    [
      "Ativos",
      "Em uso",
      "Manutenção",
      "Valor demo"
    ],
    [
      "86",
      "78",
      "8",
      "R$ 246 mil"
    ]
  ],
  "maintenance": [
    [
      "Equipamento",
      "Tipo de manutenção",
      "Responsável",
      "Próxima revisão",
      "Status"
    ],
    [
      [
        "Motor demo 01",
        "Preventiva",
        "Equipe náutica",
        "08/12/2026",
        "Agendado"
      ],
      [
        "Equipamento demo 02",
        "Corretiva",
        "Manutenção",
        "07/12/2026",
        "Em andamento"
      ],
      [
        "Sistema demo 03",
        "Preventiva",
        "Equipe técnica",
        "06/12/2026",
        "Concluído"
      ]
    ],
    [
      "Preventivas",
      "Corretivas",
      "Pendências",
      "Concluídas"
    ],
    [
      "14",
      "3",
      "5",
      "12"
    ]
  ],
  "documents": [
    [
      "Documento",
      "Categoria",
      "Vencimento",
      "Versão",
      "Status"
    ],
    [
      [
        "Contrato demo de garagem",
        "Contrato",
        "31/12/2026",
        "v1",
        "Assinado"
      ],
      [
        "Termo demo de locação",
        "Termo",
        "—",
        "v2",
        "Rascunho"
      ],
      [
        "Política operacional demo",
        "Política",
        "—",
        "v1",
        "Em revisão"
      ]
    ],
    [
      "Documentos",
      "Contratos",
      "A assinar",
      "A vencer"
    ],
    [
      "64",
      "22",
      "4",
      "3"
    ]
  ],
  "media": [
    [
      "Arquivo",
      "Tipo",
      "Departamento",
      "Tamanho",
      "Status"
    ],
    [
      [
        "Marina — imagem demonstrativa",
        "Foto",
        "Marina",
        "2,4 MB",
        "Aprovado"
      ],
      [
        "Apresentação demo de serviço",
        "Vídeo",
        "Aluguel",
        "12 MB",
        "Em revisão"
      ],
      [
        "Boas-vindas demo",
        "Áudio",
        "Comercial",
        "480 KB",
        "Aprovado"
      ]
    ],
    [
      "Arquivos",
      "Fotos",
      "Vídeos",
      "Áudios"
    ],
    [
      "128",
      "84",
      "32",
      "12"
    ]
  ],
  "reports": [
    [
      "Relatório",
      "Departamento",
      "Frequência",
      "Última atualização",
      "Status"
    ],
    [
      [
        "Resultado financeiro",
        "Financeiro",
        "Mensal",
        "07/12/2026",
        "Disponível"
      ],
      [
        "Ocupação e reservas",
        "Operações",
        "Semanal",
        "07/12/2026",
        "Disponível"
      ],
      [
        "Conversão comercial",
        "Vendas",
        "Diária",
        "07/12/2026",
        "Agendado"
      ]
    ],
    [
      "Relatórios",
      "Painéis",
      "Agendados",
      "Departamentos"
    ],
    [
      "18",
      "6",
      "8",
      "10"
    ]
  ],
  "settings": [
    [
      "Configuração",
      "Escopo",
      "Valor demo",
      "Atualização",
      "Status"
    ],
    [
      [
        "Fuso horário",
        "Empresa",
        "America/Fortaleza",
        "07/12/2026",
        "Ativo"
      ],
      [
        "Idioma",
        "Interface",
        "Português (BR)",
        "07/12/2026",
        "Ativo"
      ],
      [
        "MFA",
        "Segurança",
        "Administradores e gerentes",
        "07/12/2026",
        "Ativo"
      ]
    ],
    [
      "Departamentos",
      "Papéis de acesso",
      "Regras",
      "Ambiente"
    ],
    [
      "10",
      "4",
      "12",
      "Demo"
    ]
  ],
  "integrations": [
    [
      "Integração",
      "Categoria",
      "Ambiente",
      "Última verificação",
      "Status"
    ],
    [
      [
        "Supabase",
        "Database",
        "Desenvolvimento",
        "—",
        "Não conectado nesta demo"
      ],
      [
        "Vercel",
        "Hosting",
        "Preview",
        "—",
        "Não conectado nesta demo"
      ],
      [
        "n8n",
        "Automação",
        "Planejado",
        "—",
        "Pendente"
      ],
      [
        "Meta",
        "WhatsApp / Instagram",
        "Fase Mary",
        "—",
        "Pendente"
      ]
    ],
    [
      "Integrações",
      "Planejadas",
      "Webhooks",
      "Automações"
    ],
    [
      "8",
      "8",
      "0",
      "0"
    ]
  ],
  "audit": [
    [
      "Ação",
      "Ator",
      "Recurso",
      "Data",
      "Status"
    ],
    [
      [
        "Edição de cadastro demo",
        "Operador demo",
        "CRM",
        "07/12 · 10:42",
        "Sucesso"
      ],
      [
        "Acesso demo",
        "Gerente demo",
        "Financeiro",
        "07/12 · 09:15",
        "Sucesso"
      ],
      [
        "Tentativa de acesso demo",
        "Operador demo",
        "Configurações",
        "07/12 · 09:02",
        "Bloqueado"
      ]
    ],
    [
      "Eventos demo",
      "Acessos",
      "Alterações",
      "Bloqueios"
    ],
    [
      "124",
      "86",
      "32",
      "6"
    ]
  ],
  "inbox": [
    [
      "Conversa",
      "Canal",
      "Assunto",
      "Última mensagem",
      "Status"
    ],
    [
      [
        "Cliente demo A",
        "WhatsApp",
        "Reserva de lancha",
        "10:42",
        "Novo"
      ],
      [
        "Cliente demo B",
        "Instagram",
        "Hospedagem",
        "09:15",
        "Em atendimento"
      ],
      [
        "Equipe demo",
        "Interno",
        "Consulta operacional",
        "09:02",
        "Pendente"
      ]
    ],
    [
      "Conversas",
      "Novas",
      "Em atendimento",
      "Pendentes"
    ],
    [
      "12",
      "4",
      "5",
      "3"
    ]
  ]
};
export const extra:Record<string,[string[],string[][]]>={
  "crm|Leads": [
    [
      "Lead",
      "Origem",
      "Interesse",
      "Responsável",
      "Status"
    ],
    [
      [
        "Lead demo 01",
        "Instagram",
        "Jet ski",
        "Comercial",
        "Novo"
      ],
      [
        "Lead demo 02",
        "WhatsApp",
        "Pousada",
        "Comercial",
        "Qualificado"
      ],
      [
        "Lead demo 03",
        "Indicação",
        "Eventos",
        "Comercial",
        "Em negociação"
      ]
    ]
  ],
  "crm|Segmentos": [
    [
      "Segmento",
      "Critério",
      "Clientes demo",
      "Última atualização",
      "Status"
    ],
    [
      [
        "Recorrentes",
        "2+ visitas",
        "48",
        "07/12/2026",
        "Ativo"
      ],
      [
        "VIP",
        "Classificação demo",
        "12",
        "07/12/2026",
        "Ativo"
      ],
      [
        "Inativos",
        "90 dias sem visita",
        "34",
        "07/12/2026",
        "Ativo"
      ]
    ]
  ],
  "crm|Relacionamento": [
    [
      "Interação",
      "Cliente",
      "Canal",
      "Data",
      "Status"
    ],
    [
      [
        "Solicitação de retorno",
        "Cliente demo A",
        "WhatsApp",
        "07/12/2026",
        "Pendente"
      ],
      [
        "Feedback pós-visita",
        "Cliente demo B",
        "Interno",
        "06/12/2026",
        "Concluído"
      ]
    ]
  ],
  "sales|Propostas": [
    [
      "Proposta",
      "Cliente",
      "Valor demo",
      "Validade",
      "Status"
    ],
    [
      [
        "PROP-001",
        "Cliente demo A",
        "R$ 2.400",
        "10/12/2026",
        "Proposta enviada"
      ],
      [
        "PROP-002",
        "Cliente demo B",
        "R$ 12.500",
        "15/12/2026",
        "Em negociação"
      ]
    ]
  ],
  "sales|Negociações": [
    [
      "Negociação",
      "Cliente",
      "Oferta",
      "Próximo contato",
      "Status"
    ],
    [
      [
        "NEG-001",
        "Cliente demo A",
        "Passeio de lancha",
        "08/12/2026",
        "Em negociação"
      ],
      [
        "NEG-002",
        "Cliente demo B",
        "Evento privado",
        "09/12/2026",
        "Em negociação"
      ]
    ]
  ],
  "sales|Metas": [
    [
      "Meta",
      "Responsável",
      "Objetivo demo",
      "Realizado demo",
      "Status"
    ],
    [
      [
        "Receita mensal",
        "Comercial",
        "R$ 160.000",
        "R$ 128.450",
        "Em andamento"
      ],
      [
        "Novos clientes",
        "Comercial",
        "80",
        "32",
        "Em andamento"
      ]
    ]
  ],
  "bookings|Bloqueios": [
    [
      "Bloqueio",
      "Recurso",
      "Início",
      "Fim",
      "Status"
    ],
    [
      [
        "BLQ-001",
        "Lancha demo 01",
        "07/12 · 09:00",
        "07/12 · 10:00",
        "Bloqueado"
      ],
      [
        "BLQ-002",
        "Quarto demo 03",
        "08/12 · 10:00",
        "08/12 · 12:00",
        "Manutenção"
      ]
    ]
  ],
  "bookings|Lista de espera": [
    [
      "Solicitação",
      "Cliente",
      "Serviço",
      "Data desejada",
      "Status"
    ],
    [
      [
        "ESP-001",
        "Cliente demo A",
        "Jet ski",
        "12/12/2026",
        "Pendente"
      ],
      [
        "ESP-002",
        "Cliente demo B",
        "Pousada",
        "19/12/2026",
        "Pendente"
      ]
    ]
  ],
  "restaurant|Cardápio": [
    [
      "Item",
      "Categoria",
      "Preço demo",
      "Disponibilidade",
      "Status"
    ],
    [
      [
        "Prato demonstrativo A",
        "Principais",
        "R$ 89,00",
        "Disponível",
        "Ativo"
      ],
      [
        "Entrada demonstrativa",
        "Entradas",
        "R$ 42,00",
        "Disponível",
        "Ativo"
      ],
      [
        "Bebida demonstrativa",
        "Bebidas",
        "R$ 16,00",
        "Indisponível",
        "Inativo"
      ]
    ]
  ],
  "restaurant|Reservas de mesa": [
    [
      "Reserva",
      "Cliente",
      "Mesa",
      "Horário",
      "Status"
    ],
    [
      [
        "#RR071226001",
        "Cliente demo A",
        "Mesa 03",
        "13:00",
        "Confirmado"
      ],
      [
        "#RR071226002",
        "Cliente demo B",
        "Mesa 08",
        "15:00",
        "Aguardando pagamento"
      ]
    ]
  ],
  "restaurant|Comandas": [
    [
      "Comanda",
      "Mesa",
      "Itens",
      "Subtotal demo",
      "Status"
    ],
    [
      [
        "CMD-001",
        "Mesa 01",
        "4",
        "R$ 236,00",
        "Aberto"
      ],
      [
        "CMD-004",
        "Mesa 04",
        "3",
        "R$ 158,00",
        "Em andamento"
      ]
    ]
  ],
  "restaurant|Cozinha": [
    [
      "Pedido",
      "Mesa",
      "Item",
      "Tempo demo",
      "Status"
    ],
    [
      [
        "PED-001",
        "Mesa 01",
        "Prato demo A",
        "12 min",
        "Em preparo"
      ],
      [
        "PED-002",
        "Mesa 04",
        "Entrada demo",
        "5 min",
        "Novo"
      ],
      [
        "PED-003",
        "Mesa 03",
        "Bebida demo",
        "2 min",
        "Pronto"
      ]
    ]
  ],
  "hotel|Check-in e check-out": [
    [
      "Hóspede",
      "Acomodação",
      "Entrada",
      "Saída",
      "Status"
    ],
    [
      [
        "Cliente demo A",
        "Quarto 01",
        "07/12 · 14:00",
        "09/12 · 12:00",
        "Agendado"
      ],
      [
        "Cliente demo B",
        "Quarto 04",
        "06/12 · 14:00",
        "08/12 · 12:00",
        "Ocupado"
      ]
    ]
  ],
  "hotel|Governança": [
    [
      "Acomodação",
      "Tarefa",
      "Responsável",
      "Prazo",
      "Status"
    ],
    [
      [
        "Quarto 03",
        "Limpeza",
        "Equipe demo A",
        "12:00",
        "Em andamento"
      ],
      [
        "Quarto 02",
        "Inspeção",
        "Equipe demo B",
        "13:00",
        "Pendente"
      ]
    ]
  ],
  "hotel|Tarifas": [
    [
      "Tarifa",
      "Categoria",
      "Período",
      "Valor demo",
      "Status"
    ],
    [
      [
        "Diária demonstrativa",
        "Standard",
        "07–20/12",
        "R$ 380",
        "Ativo"
      ],
      [
        "Diária demonstrativa suíte",
        "Suíte",
        "07–20/12",
        "R$ 560",
        "Ativo"
      ]
    ]
  ],
  "finance|Contas a receber": [
    [
      "Título",
      "Cliente",
      "Vencimento",
      "Valor demo",
      "Status"
    ],
    [
      [
        "CR-001",
        "Cliente demo A",
        "07/12/2026",
        "R$ 750,00",
        "Recebido"
      ],
      [
        "CR-002",
        "Cliente demo B",
        "10/12/2026",
        "R$ 1.480,00",
        "Aguardando pagamento"
      ]
    ]
  ],
  "finance|Contas a pagar": [
    [
      "Título",
      "Fornecedor",
      "Vencimento",
      "Valor demo",
      "Status"
    ],
    [
      [
        "CP-001",
        "Fornecedor demo A",
        "09/12/2026",
        "R$ 1.280,00",
        "Pendente"
      ],
      [
        "CP-002",
        "Fornecedor demo B",
        "05/12/2026",
        "R$ 340,00",
        "Pago"
      ]
    ]
  ],
  "finance|Conciliação": [
    [
      "Transação",
      "Método",
      "Referência",
      "Valor demo",
      "Status"
    ],
    [
      [
        "TX-DEMO-001",
        "PIX",
        "CR-001",
        "R$ 750,00",
        "Conciliado"
      ],
      [
        "TX-DEMO-002",
        "Cartão",
        "CR-002",
        "R$ 1.480,00",
        "Pendente"
      ]
    ]
  ],
  "finance|Comissões": [
    [
      "Comissão",
      "Parceiro",
      "Origem",
      "Valor demo",
      "Status"
    ],
    [
      [
        "COM-001",
        "Parceiro demo A",
        "Habilitação",
        "R$ 180,00",
        "Pendente"
      ],
      [
        "COM-002",
        "Parceiro demo B",
        "Eventos",
        "R$ 250,00",
        "Pago"
      ]
    ]
  ],
  "finance|Centro de custos": [
    [
      "Centro de custo",
      "Departamento",
      "Orçamento demo",
      "Realizado demo",
      "Status"
    ],
    [
      [
        "Náutica",
        "Marina",
        "R$ 20.000",
        "R$ 12.400",
        "Ativo"
      ],
      [
        "Alimentação",
        "Laté 28",
        "R$ 18.000",
        "R$ 14.200",
        "Ativo"
      ]
    ]
  ],
  "settings|Usuários e permissões": [
    [
      "Usuário",
      "Papel",
      "Departamento",
      "MFA",
      "Status"
    ],
    [
      [
        "Admin demo",
        "Administrador",
        "Todos",
        "Obrigatório",
        "Ativo"
      ],
      [
        "Gerente demo",
        "Gerente",
        "Marina",
        "Obrigatório",
        "Ativo"
      ],
      [
        "Operador demo",
        "Operador",
        "Pousada",
        "Configurável",
        "Ativo"
      ]
    ]
  ],
  "settings|Catálogo de serviços": [
    [
      "Serviço",
      "Departamento",
      "Unidade",
      "Preço demo",
      "Status"
    ],
    [
      [
        "Jet ski demo",
        "Aluguel",
        "Hora",
        "R$ 250,00",
        "Rascunho"
      ],
      [
        "Suíte demo",
        "Pousada",
        "Noite",
        "R$ 560,00",
        "Rascunho"
      ],
      [
        "Mesa demo",
        "Laté 28",
        "Reserva",
        "Sob consulta",
        "Rascunho"
      ]
    ]
  ],
  "settings|Regras operacionais": [
    [
      "Regra",
      "Escopo",
      "Valor demo",
      "Versão",
      "Status"
    ],
    [
      [
        "Duração mínima",
        "Aluguel",
        "60 minutos",
        "v1",
        "Ativo"
      ],
      [
        "Bloqueio de reserva",
        "Reservas",
        "Configurável",
        "v1",
        "Rascunho"
      ],
      [
        "Cancelamento",
        "Financeiro",
        "A validar",
        "v1",
        "Rascunho"
      ]
    ]
  ],
  "integrations|Webhooks": [
    [
      "Evento",
      "Origem",
      "Última execução",
      "Tentativas",
      "Status"
    ],
    [
      [
        "payment.updated",
        "Gateway a definir",
        "—",
        "0",
        "Pendente"
      ],
      [
        "booking.created",
        "ERP",
        "—",
        "0",
        "Pendente"
      ]
    ]
  ],
  "integrations|Automações": [
    [
      "Workflow",
      "Gatilho",
      "Destino",
      "Execuções demo",
      "Status"
    ],
    [
      [
        "Lembrete de reserva",
        "Reserva confirmada",
        "WhatsApp futuro",
        "0",
        "Rascunho"
      ],
      [
        "Alerta de estoque",
        "Estoque baixo",
        "Interno",
        "0",
        "Rascunho"
      ]
    ]
  ],
  "inbox|Consultas #WPP": [
    [
      "Consulta",
      "Departamento",
      "Assunto",
      "Prioridade",
      "Status"
    ],
    [
      [
        "#WPP000001",
        "Marina",
        "Política de serviço demo",
        "Normal",
        "Pendente"
      ],
      [
        "#WPP000002",
        "Financeiro",
        "Aprovação demo",
        "Alta",
        "Pendente"
      ]
    ]
  ]
};
