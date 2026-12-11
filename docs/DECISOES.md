# Decisões do projeto (porte do MuseScore para iPad com escrita à caneta)

Registro das decisões tomadas, para não se perderem entre sessões.
Vai para a raiz do repositório quando ele for criado (etapa 1).

| # | Data | Decisão | Motivo |
|---|------|---------|--------|
| 1 | 2026-12-10 | **Público: só o dono.** Amigos fora do escopo. | Decisão do usuário. Dispensa conta paga da Apple e distribuição para terceiros. |
| 2 | 2026-12-10 | **Sem Mac.** Compilar em máquinas macOS do GitHub Actions; instalar no iPad pelo Windows (Sideloadly ou SideStore) com Apple ID gratuito. | Usuário não tem Mac. Actions é grátis e ilimitado para repositório público. Apple ID gratuito: app expira a cada 7 dias; SideStore renova no próprio iPad. |
| 3 | 2026-12-10 | **Repositório público no GitHub** (conta do usuário). | Usuário indiferente; público mantém a compilação grátis. |
| 4 | 2026-12-10 | **Arquitetura "motor + interface nativa"** (caminho B, como o Aria): só o motor do MuseScore (desenho, edição, reprodução, arquivos) em C++; interface toda nativa do iPad (SwiftUI/UIKit). | Escolha do usuário. Caneta, rejeição de palma, Split View e Stage Manager são muito mais simples com UIKit/PencilKit nativos. Paletas e menus precisam ser refeitos. |
| 5 | 2026-12-10 | **Base: MuseScore oficial 4.7.8**, porte próprio. Aria (GPLv3) é a referência principal; trechos reaproveitados do Aria mantêm crédito e licença. | Pedido original do usuário. |
| 6 | 2026-12-10 | **CantoForge rejeitado como base**; usado só como checklist de problemas de compilação. | 12 commits de um autor em uma semana (out/2026), sem issues, sem CI, sem testes, testado em 1 aparelho; caneta, retrato e multitarefa não testados. |
| 7 | 2026-12-10 | **HOMUS: não versionar os dados nem modelos treinados com ele** no repositório público; ficam só no aparelho do usuário. | HOMUS não declara licença (= todos os direitos reservados). Uso pessoal é ok. |
| 8 | 2026-12-10 | **Reconhecimento aprende com a letra do usuário** (poucos exemplos por símbolo), com HOMUS como ponto de partida; símbolos de tamanho variável (ligaduras, barras, crescendo) por geometria. | No artigo do HOMUS: ~7% de erro com 3 exemplos do próprio autor vs ~15% com outras pessoas. |

| 9 | 2026-12-11 | **Motor = MuseScore v4.7.8 oficial + patch do Aria** (`engine/patches/0001-aria-engine-fixes.patch`, 45 arquivos: correções de travamento e ajustes de iOS), gerado pelo workflow `engine-patch` a partir do Aria `da1bb69`. Aplica no 4.7.8 sem conflito. | Reaproveita correções testadas pelo Aria sem perder a base oficial. |
| 10 | 2026-12-11 | **Qt 6.10.2** (mesmo do CI oficial do MuseScore 4.7.8), instalado por aqtinstall na nuvem. | Versão suportada oficialmente pelo 4.7.8. |
| 11 | 2026-12-11 | **Máquinas Intel do GitHub (`macos-15-intel`)** para compilar e testar. | As bibliotecas do Qt para simulador são x86_64; Intel evita Rosetta e tem mais memória (14 GB). Imagens Intel acabam no 2º semestre de 2027: rever até lá. |
| 12 | 2026-12-11 | **Banco de sons: MuseScore_General.sf2** (MIT), baixado na compilação. | O caminho de áudio do Aria só aceita .sf2. Deixa o app grande (~250 MB); otimizar depois. |
| 13 | 2026-12-11 | **Identificador do app:** `io.github.victorlrlbv.pauta`. | Necessário para instalar; não depende de conta paga. |
| 14 | 2026-12-11 | **Páginas desenhadas em vetor (PDF)**, mostradas em blocos (CATiledLayer). | O motor entrega PDF; fica nítido em qualquer zoom e gasta pouca memória. |
| 15 | 2026-12-11 | **Arranjo da tela por largura:** ≥ 820 pt = barra lateral em pé; 560–820 = ferramentas na barra de cima; < 560 (Split View estreito, iPad mini em retrato com app ao lado) = ferramentas num menu. Paleta logo acima da prancheta (ou no rodapé com ela fechada). | Reorganiza em vez de encolher; todos os botões com 44 pt ou mais. |
| 16 | 2026-12-11 | **Prancheta: pauta com no máximo 30 pt por espaço**, 80% para o compasso atual e 20% para "próximo compasso"; escrever na faixa da direita converte o atual e avança. Piano/órgão/harpa = 2 pautas (sol e fá); instrumentos graves em clave de fá. | Espaço confortável para a caneta e conversão "ao sair do compasso" sem botão. |
| 17 | 2026-12-11 | **Reconhecimento em duas camadas:** geometria (cabeças, hastes, bandeirolas, barras, pontos, ligaduras, crescendos) + comparação de traços $P para símbolos de forma fixa (acidentes, pausas, letras de dinâmica, acento, fermata, 3). Modelos de fábrica desenhados por código + exemplos do usuário. Sem HOMUS. | $P usa ordem e direção dos traços, funciona offline e aprende com 1 exemplo. HOMUS ficou fora por licença. |
| 18 | 2026-12-11 | **Desfazer uma conversão = reabrir a cópia salva antes de converter** e devolver a tinta original. | Garante voltar exatamente ao estado anterior, com qualquer número de operações internas do MuseScore. |
| 19 | 2026-12-11 | **Altura das notas na partitura:** o app toca no ponto com a entrada de notas do próprio MuseScore e lê a altura que ele daria (depois desfaz). Na prancheta, calcula pela clave e armadura. | Usa a regra do MuseScore (clave, armadura, transposição) em vez de recriá-la. |
| 20 | 2026-12-11 | **Compasso que não fecha:** avisa e pergunta (Corrigir / Converter assim). "Converter assim" só aparece quando falta tempo (o MuseScore completa com pausas); se sobra, só Corrigir. Nunca apaga nem inventa nota. | Pedido do usuário. |
| 21 | 2026-12-11 | **Teste automático no simulador** com escrita sintética (gerada por código) e capturas de cada arranjo de tela. Não substitui o teste com a caneta de verdade. | Não há Mac nem iPad na compilação; a caneta, a palma e a letra real só se testam no aparelho. |

## Fatos verificados (etapa 0)
- Tag `v4.7.8` existe no repositório oficial (commit f40e0764) e é a estável mais recente.
- MuseScore 4.7.8 exige Qt 6.8–6.10 (CI oficial usa 6.10.2). Qt 6.10 suporta iOS/iPadOS 17+.
- Muse Sounds (MuseSampler) é carregado em tempo de execução e não pode rodar no iOS; som pelo FluidSynth + MS Basic (MIT).
- Inserção pelas APIs `INotationInteraction` / `INotationNoteInput`; uma conversão = um passo de desfazer via `prepareChanges`/`lock`/`unlock`/`commitChanges` (como `src/engraving/api/v1/score.cpp`).

## Em aberto
- Confirmar suposições da seção 7 de PLANO-ETAPA-0.md (caneta direto na partitura, pt-BR, tema do sistema, sem teclado de piano, app Arquivos, nome provisório "Pauta").
- Modelo do iPad, versão do iPadOS e modelo da caneta.
