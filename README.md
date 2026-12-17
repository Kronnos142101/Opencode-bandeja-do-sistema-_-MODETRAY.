OpenCode - Bandeja (minimizar para a bandeja) - pacote portatil
===============================================================
Creditos: kronnos142101

Veja NOTA-DE-MODIFICACOES.txt para a explicacao completa do que e alterado.

COMO USAR EM OUTRO PC
1. Extraia esta pasta para um local gravavel (ex.: Documentos ou Desktop) no PC de destino.
2. Deixe o OpenCode aberto ou fechado; o instalador fecha e reabre sozinho se precisar.
3. Clique duas vezes em: Instalar-OpenCode-Bandeja.cmd
4. Aguarde a mensagem "Concluido". O OpenCode sera reaberto ja com o recurso.

O QUE O INSTALADOR FAZ
- Aplica o patch no app.asar do OpenCode Desktop: minimizar ou fechar esconde a janela
  e remove o botao da barra de tarefas; o app fica apenas no icone da bandeja (parte do
  relogio), com menu "Abrir OpenCode" / "Sair do OpenCode".
- Desativa atualizacoes automaticas: renomeia resources\app-update.yml para
  app-update.yml.disabled e remove o cache do instalador do atualizador.
- Reativa as notificacoes do Windows para o OpenCode (o aviso da bandeja volta a aparecer).
- Mantem um backup do app.asar original em: backup\app.asar.<versao>.orig
- Gera o log em: instalacao.log

REQUISITOS
- OpenCode Desktop instalado (testado na versao 2.5.1, instalacao padrao por usuario).
- Nao precisa de Node, Python ou internet; usa apenas o PowerShell do Windows.
- Se o Windows/SmartScreen pedir confirmacao, escolha Executar.

INICIAR MINIMIZADO NO LOGON (OPCIONAL)
- Clique duas vezes em: Ativar-Inicio-Minimizado.cmd
- Para remover: Desativar-Inicio-Minimizado.cmd  (ou apague o atalho OpenCode-minimized.vbs
  da pasta Inicializar do Windows).

OBSERVACOES
- Atualizacoes automaticas estao desligadas. Para atualizar o OpenCode no futuro sera
  preciso baixar/instalar manualmente uma versao nova; isso substitui o app.asar e remove
  o patch (basta rodar este pacote de novo depois).
- Para reverter: feche o OpenCode, copie backup\app.asar.<versao>.orig por cima de
  resources\app.asar e renomeie app-update.yml.disabled de volta para app-update.yml.
- Se o OpenCode mudar muito a estrutura em versoes futuras, o script avisa e nao
  substitui o app.asar (o backup permanece intacto).
