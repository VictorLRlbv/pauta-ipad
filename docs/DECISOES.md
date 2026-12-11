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

## Fatos verificados (etapa 0)
- Tag `v4.7.8` existe no repositório oficial (commit f40e0764) e é a estável mais recente.
- MuseScore 4.7.8 exige Qt 6.8–6.10 (CI oficial usa 6.10.2). Qt 6.10 suporta iOS/iPadOS 17+.
- Muse Sounds (MuseSampler) é carregado em tempo de execução e não pode rodar no iOS; som pelo FluidSynth + MS Basic (MIT).
- Inserção pelas APIs `INotationInteraction` / `INotationNoteInput`; uma conversão = um passo de desfazer via `prepareChanges`/`lock`/`unlock`/`commitChanges` (como `src/engraving/api/v1/score.cpp`).

## Em aberto
- Confirmar suposições da seção 7 de PLANO-ETAPA-0.md (caneta direto na partitura, pt-BR, tema do sistema, sem teclado de piano, app Arquivos, nome provisório "Pauta").
- Modelo do iPad, versão do iPadOS e modelo da caneta.
