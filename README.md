# Pauta (nome provisório)

App pessoal para iPad que escreve partituras com Apple Pencil e as transforma em notação editável,
usando o motor do [MuseScore Studio](https://github.com/musescore/MuseScore) 4.7.8.

Projeto não oficial, sem ligação com a MuseScore BVBA. "MuseScore" é marca de seus donos.

## Como está organizado

| Pasta | O que tem |
|---|---|
| `engine/` | Como baixar o MuseScore 4.7.8 oficial, os ajustes (patches) e a ponte C++/Objective-C++ que o app usa |
| `app/` | App nativo do iPad (SwiftUI/UIKit) |
| `.github/workflows/` | Compilação na nuvem (macOS do GitHub Actions) |
| `docs/` | Plano, decisões ([DECISOES.md](docs/DECISOES.md)) e relatórios de cada etapa |

## Licença

GPLv3 (veja [LICENSE](LICENSE)). Créditos e licenças de terceiros em [NOTICE.md](NOTICE.md).
