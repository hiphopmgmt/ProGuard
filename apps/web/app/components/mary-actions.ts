'use server';
import { access } from '../../lib/access';
import { maryModules } from '../../lib/mary-erp.mjs';
import { guidedTools } from '../../lib/mary-erp-toolkit';

export async function maryCatalog() {
  const { membership } = await access();
  if (!membership) throw Error('Access denied');
  const role = membership.role;
  const tools = guidedTools(role);
  const extra = ['listar departamentos', 'prioridades'];
  if (role !== 'finance')
    extra.push(
      'listar serviços',
      'buscar cliente | nome exato',
      'criar cliente | departamento | nome | e-mail ou - | telefone ou -',
      'criar pré-reserva | ID cliente | ID serviço | ID recurso | início ISO | fim ISO | pessoas',
      'vagas livres',
      'jet skis na garagem',
      'insights náuticos',
      'embarcação | nome ou registro',
      'nova solicitação náutica | nome ou registro | saída ISO ou - | retorno ISO ou - | ocupação ou - | responsável ou - | destino ou - | referência única',
      'atualizar ficha técnica | nome ou registro | campo | valor | referência única',
      ...[
        'iniciar preparação',
        'marcar pronta',
        'marcar navegando',
        'iniciar subida',
        'marcar retornada',
        'registrar giro motor',
      ].map((op) => op + ' | nome ou registro | versão | evidência | CONFIRMO | referência única'),
    );
  if (['admin', 'manager'].includes(role))
    extra.push('listar recursos', 'buscar patrimônio | nome exato', 'buscar parceiro | nome exato');
  if (['admin', 'finance'].includes(role))
    extra.push(
      'criar despesa | departamento | valor em reais | vencimento | descrição | referência única',
      'criar conta a receber | departamento | valor em reais | vencimento | descrição | referência única',
      'preparar fechamento | departamento | início | fim | observação',
    );
  return { modules: maryModules(role), tools, extra };
}
