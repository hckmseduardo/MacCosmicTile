# MacCosmicTile — guia em português

Gerenciador de janelas nativo em Swift, inspirado no COSMIC, com tiling independente por monitor e borda de foco.

[Site oficial](https://cosmictile.app.amazing-ai.tools) · [Baixar para Mac Apple Silicon](https://cosmictile.app.amazing-ai.tools/#download) · [README completo](../README.md)

![Janela nativa de ajustes do CosmicTile](images/settings.png)

A pequena prévia de layout dentro dos ajustes é ilustrativa. As screenshots mostram a interface real do app, sem capturar conteúdo de janelas pessoais.

## Instalação

1. Baixe o ZIP **macOS arm64** na página de releases.
2. Extraia e mova `CosmicTile.app` para **Aplicativos**.
3. Abra o app e procure **▦** na barra de menus.
4. Em **Ajustes do Sistema → Privacidade e Segurança → Acessibilidade**, permita o CosmicTile.
5. No painel do app ou nos ajustes, ative apenas os monitores desejados.

A build é assinada localmente, sem notarização Apple. O macOS pode exigir **Abrir Mesmo Assim**, em Privacidade e Segurança, na primeira execução. Não é necessário desativar Gatekeeper nem SIP. Após uma atualização, pode ser necessário remover e adicionar novamente a autorização de Acessibilidade.

## Abrir ao iniciar sessão

Em **Ajustes → Geral**, ative **Abrir ao iniciar sessão** para que o CosmicTile apareça na barra de menus ao entrar na sua conta. Se o macOS pedir autorização, clique em **Abrir Itens de Início…** e permita a abertura nos Ajustes do Sistema. Para desativar, desmarque a mesma opção.

## Temporizador e hidratação

Abra **Temporizador e hidratação…** na barra de menus e clique em **Novo temporizador** para cada contagem. Defina a duração em minutos e clique em **Iniciar**. Cada cartão pode ser movido, pausado, zerado ou ocultado. O cartão reaparece em laranja ao terminar. Na lista dos ajustes, selecione um temporizador para mostrá-lo ou removê-lo.

Em **URL ao terminar**, cole um endereço HTTP ou HTTPS, ou abra a aba desejada no navegador e clique em **Usar página atual** no cartão. A captura depende do navegador e da permissão de Acessibilidade. Quando o tempo acabar, clique em **Abrir link** no cartão para abrir a página no navegador padrão.

O alerta azul lembra de beber água no intervalo escolhido. **Já bebi** registra o horário da confirmação e o volume escolhido (inicialmente 250 mL). **Pular** dispensa o aviso. Os dois mantêm o próximo lembrete no horário previsto. Em **Estatísticas de hidratação…**, consulte o histórico deste Mac e os totais de hoje, dos últimos sete dias e de todo o período.

Ao reabrir o CosmicTile, inclusive depois de reiniciar o computador, as contagens em andamento descontam o tempo que o app passou fechado. As pausadas continuam pausadas. Se o prazo terminou, o cartão reaparece com **Abrir link** se houver um endereço válido salvo. Vários lembretes de água vencidos geram um único aviso, e o próximo mantém o horário previsto.

## Monitores independentes

**Control + Option + T** alterna o monitor da janela focada; sem uma janela disponível, usa a tela sob o ponteiro. **Control + Option + Shift + T** alterna todos. Desativar um monitor restaura as posições das janelas dele e mantém os outros como estavam. Novos monitores iniciam desativados.

Cada página comporta até quatro janelas elegíveis. Use **Control + Option + Page Up/Down** ou os controles rápidos para navegar no monitor focado. Em teclados compactos, **Fn + seta para cima/baixo** envia Page Up/Down. As outras páginas ficam minimizadas no Dock. Selecionar uma janela minimizada pelo Dock ou pelo menu Janela do aplicativo ativa a página dela. Ao desativar o tiling ou sair, o CosmicTile restaura as janelas que minimizou.

O painel fecha com **Esc**, clique fora, **Fechar ×** ou outro clique no ícone da barra.

## Destaque e aparência

Abra **Ajustes, cores e guia de atalhos…** para ativar a borda da janela focada, escolher cor e espessura. A borda não recebe cliques nem rouba foco. Ela aparece apenas em janelas gerenciadas, nas telas com tiling ativo. Espaçamento e orientação das novas divisões ficam no painel rápido.

## Atalhos

| Combinação | Ação |
| --- | --- |
| Control + Option + T / Y | Alternar monitor focado |
| Control + Option + Shift + T | Alternar todos os monitores |
| Control + Option + F / G | Alternar janela flutuante |
| Control + Option + setas | Mudar foco |
| Control + Option + Page Up/Down | Mudar de página no monitor focado |
| Control + Option + Shift + setas | Trocar janelas de posição |
| Control + Option + R | Entrar/sair do redimensionamento |
| Setas no modo R | Esquerda/direita: reduzir/aumentar largura; cima/baixo: reduzir/aumentar altura |
| Esc / Enter no modo R | Sair do redimensionamento |
| Control + Option + Command + setas | Redimensionar diretamente |
| Control + Option + O | Girar orientação da divisão |
| Control + Option + M | Mover ao próximo monitor |

![Guia nativo de atalhos](images/shortcuts.png)

## Compilar

Requer Swift 6.2 / Xcode 26 ou posterior. No diretório do repositório:

```sh
swift test
./build-app.sh
open dist/CosmicTile.app
```

## Estado atual

Versão inicial: ainda não tem pilhas com abas, arraste com prévia, regras por aplicativo nem layouts persistentes por Space. Aplicativos podem impor tamanhos mínimos e recusar ajustes; por isso, sobreposição em cenários apertados ainda é possível. Há 35 testes automatizados do motor e geometria. A interface foi inspecionada em execução, mas o comportamento com todos os aplicativos e combinações de monitores ainda precisa de validação.

## Atualizações

No painel rápido, **Verificar atualizações…** consulta novas versões no GitHub. A consulta automática ocorre ao iniciar e no máximo uma vez por dia. Ao escolher **Instalar e reiniciar**, o CosmicTile baixa e verifica a atualização, substitui o app no mesmo local e reabre. Se a nova versão falhar ao iniciar, a anterior é restaurada. **Lembrar depois** adia o aviso até a próxima verificação diária. **Ignorar esta versão** guarda a escolha mesmo após reiniciar e só volta a avisar quando houver uma versão compatível mais recente. Você pode reconsiderar a qualquer momento em **Verificar atualizações…**.

Para receber atualizações sem confirmar cada versão, marque **Instalar e reabrir automaticamente** no painel rápido. A opção começa desmarcada. Ao ativá-la, o CosmicTile verifica se há uma atualização e passa a instalar as próximas versões compatíveis enquanto estiver aberto. Desmarcar **Verificar diariamente** também desativa a instalação automática.

Quem usa a v0.4.1 ou anterior precisa fazer uma última instalação manual para receber o novo atualizador.
