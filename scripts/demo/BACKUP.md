# Ponto de retorno antes dos dados de demonstração

Este commit marca o ERP **sem** dados mock. O código correspondente no `develop` é `8376ba09`, com a tag `backup/erp-sem-mock-20261215`.

O banco `proguard-dev` (`xeinxhmeoetzjsoyhqii`) foi fotografado em 15/12/2026, antes de qualquer inclusão de demonstração. A fotografia fica fora do Git, porque contém os poucos cadastros já existentes:

- arquivo: `/cursor/stores/self/backups/pre-demo-20261215/snapshot.json`
- SHA-256: `1f96b76c77ce2bb132ab7c645f5b87e02b633d523d31117a673b5d8870a5f20c`

A fotografia cobre departamentos, clientes, papéis de acesso, tarefas, conhecimento, serviços, preços, blocos, vagas e recursos de reserva. Os diários operacionais grandes (execuções, fila de melhoria da Mary e eventos Meta) não entram, porque a demonstração não os altera.

Para voltar ao estado sem mock depois que a demonstração for carregada, rode o script `revert-demo-mock.sql` no mesmo projeto. Ele apaga só as linhas registradas como demonstração e devolve o flag `active` dos serviços ao valor anterior.
