# Reciclar

Aplicação iOS gratuita para encontrar ecopontos em Portugal e saber onde colocar resíduos domésticos.

O mapa, os níveis de enchimento e as estatísticas vêm da Reciclar API (`https://ecopontos-api.rgllm.workers.dev`). A app não pede conta nem início de sessão. A cobertura é parcial e inclui dados municipais. A ficha de cada ecoponto apresenta as fontes e licenças disponíveis.

Repositório: [rgllm/reciclar-ios](https://github.com/rgllm/reciclar-ios)

## Separadores

- **Mapa** - pesquisa, filtros e lista por distância ou disponibilidade. Em Informação, consulta a cobertura e as estatísticas da rede.
- **Separação** - guia por material com pesquisas recentes, itens guardados e ligação ao mapa.
- **Favoritos** - pontos guardados, locais vistos recentemente, lembretes semanais e avisos por material.

## Desenvolvimento

Xcode 27 (SDK iOS 27), iOS 26 ou mais recente, iPhone com widget e app complementar para watchOS 26 ou mais recente. Identificador `com.rgllm.reciclar`.

```sh
xcodegen generate
open Reciclar.xcodeproj
```

Esquema: `Reciclar`.

```sh
swift build --package-path Packages/ReciclarCore
swift run --package-path Packages/ReciclarCore ReciclarCoreChecks
```

O contrato HTTP que a app usa está em [BACKEND.md](BACKEND.md).

## Favoritos, Apple Watch e Atalhos

A app e o widget usam o grupo `group.com.rgllm.reciclar`. Para distribuição, associar o grupo aos dois identificadores e assinar também `com.rgllm.reciclar.watchkitapp`.
O widget lê os dois primeiros favoritos guardados. O relógio recebe até 40 favoritos e os 10 pontos mais próximos na zona consultada no iPhone. A sincronização usa WatchConnectivity e não envia a posição do utilizador. Os dados dependem da última atualização no iPhone.
O atalho “Procurar pontos de reciclagem” abre os favoritos, a camada de devoluções ou um filtro de material.

## Lembretes e sugestões

Em Favoritos, Lembretes e avisos permite agendar um lembrete semanal ou ativar avisos por ecoponto. O iOS decide quando executar a atualização em segundo plano. Só uma nova leitura do mesmo contentor que passe de pelo menos 90 % para menos de 90 % origina um aviso. As sugestões de correção abrem um email editável. As pesquisas recentes e os itens guardados do guia ficam no aparelho.

O filtro “Aberto agora” usa os horários semanais publicados e exclui horários ausentes ou não reconhecidos. Não prevê alterações em feriados.

## Medir o arranque num iPhone

A categoria `Launch` do subsistema `com.rgllm.reciclar` regista uma vez por processo
`App init to first frame: … ms`. Usa um relógio monotónico desde o início de
`ReciclarApp.init` até ao segundo callback de `CADisplayLink` da vista raiz.
É uma aproximação ao primeiro frame apresentado, não inclui o arranque do processo
anterior ao init, nem espera por mosaicos do mapa, rede ou cache. O display link
é invalidado logo após a medição.

No Xcode, instala uma build Release no iPhone. Termina a app, abre-a pelo ícone
sem debugger e consulta o registo na app Consola do Mac, com o iPhone ligado,
filtrando por `com.rgllm.reciclar` e `Launch`. Repete pelo menos cinco vezes,
mantendo o mesmo aparelho, cache, viewport e condições de rede. Compara as medianas.
Mede separadamente a instalação sem cache e o relançamento com cache preenchida.
Para uma comparação anterior/posterior, o commit que adiciona esta medição mantém
a ordem de arranque anterior; o commit seguinte adia a carga até ao primeiro frame.
O instrumento App Launch do Instruments permite também comparar o arranque completo.

## Licença

MIT. Ver [LICENSE](LICENSE).
