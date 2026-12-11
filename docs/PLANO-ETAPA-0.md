# Etapa 0 — Plano, riscos e o que você precisa ter

*10/12/2026. Decisões já tomadas estão em [DECISOES.md](DECISOES.md).*

## 1. Em uma frase

Um app de iPad só para você, com o **motor do MuseScore 4.7.8 oficial** por dentro e uma **interface nativa do iPad** por fora, como faz o Aria. O app é compilado de graça em Macs na nuvem do GitHub e instalado pelo seu PC Windows com sua conta Apple gratuita. Custo: **R$ 0**.

## 2. O que a pesquisa confirmou

**MuseScore 4.7.8**
- A versão 4.7.8 existe e é a estável mais recente.
- Usa Qt 6.8 a 6.10, que funciona no iPad (iPadOS 17 ou mais novo).
- Não tem nenhum suporte a iPad hoje. Mas a versão web, experimental, já desliga quase tudo que não roda no iPad (plugins, Muse Sounds, nuvem, atualizações), e isso serve de molde.
- O motor (desenhar, editar, desfazer, salvar .mscz, tocar) é portável. Tem funções prontas para inserir nota, pausa, acidente, ligadura, quiáltera, ponto, dinâmica e articulação pelos caminhos normais de edição. Uma conversão inteira pode virar **um único passo de desfazer**.
- **Muse Sounds não funciona no iPad**: é um programa fechado, baixado à parte, e o iPad proíbe isso. O som vem do banco básico gratuito (MS Basic): funciona, mas é mais simples.

**CantoForge**
- Não serve de base: um autor, uma semana de trabalho, sem testes e sem retorno de usuários.
- Vira checklist de armadilhas de compilação, por exemplo o iPad sendo detectado como Mac, peças faltando no pacote, o som e a abertura de arquivos.

**Aria**
- É a referência principal: seis meses de trabalho, usuários reais e testes.
- Foi ele que mostrou o caminho "motor + interface nativa".
- Tem cerca de 20 correções de travamentos do motor que vou reaproveitar, com crédito.

**Datasets (HOMUS)**
- Cobre cerca de metade do escopo da primeira versão. Faltam barras de ligação, ligaduras, quiálteras, dinâmicas, acento e tenuto.
- Não tem licença declarada. Por isso fica só no seu iPad, fora do repositório público.
- Aprender com a sua letra (3 exemplos por símbolo) teve metade dos erros de usar a letra dos outros. A tela de treino é peça central.

## 3. Como vai funcionar o dia a dia, sem Mac

1. Eu escrevo o código neste PC e mando para o GitHub (repositório público na sua conta).
2. Um Mac na nuvem do GitHub compila sozinho, roda os testes e tira as capturas de tela no simulador: iPad mini, 11" e 13", em pé e deitado, e larguras de Split View.
3. Você baixa o app pronto (arquivo .ipa) e instala no iPad pelo **SideStore** ou **Sideloadly**.
4. Caneta e palma só valem no aparelho real: nessas etapas eu preparo a versão, você testa e me conta (ou grava a tela).

**Instalação com conta Apple gratuita**

| | |
|---|---|
| Custo | R$ 0 |
| Validade | **7 dias**. O SideStore renova sozinho no iPad; o Sideloadly renova pelo PC na mesma rede Wi-Fi. |
| Limite | 3 apps instalados assim por vez (o SideStore conta como um). |
| Se expirar | O app só não abre até renovar. As partituras salvas no app Arquivos não se perdem. |
| Alternativa paga | Conta de desenvolvedor Apple, R$ 549,90/ano: dura 1 ano sem renovar. Não é necessária. |

## 4. As etapas, ajustadas ao caminho escolhido

| Etapa | O que você vai ver |
|---|---|
| 1 | App no seu iPad que abre um .mscz, mostra a partitura, faz uma edição simples, toca e salva no app Arquivos. A interface ainda é provisória. |
| 2 | Layout da seção 3 (papel primeiro, barras flutuantes, fileira de paletas, prancheta arrastável), com capturas de todos os tamanhos. |
| 3 | Caneta e prancheta registrando tinta, sem reconhecimento, com rejeição de palma do próprio iPad. |
| 4 | Reconhecimento em 3 grupos, mais a tela de treino com sua letra e a taxa de acerto de cada grupo. |
| 5 | Riscar para apagar, circular para selecionar, 3 alternativas ao tocar, acabamento. |

## 5. Riscos (do maior para o menor)

1. **Cada teste demora mais sem Mac.**
   - Cada mudança passa pela nuvem. A primeira compilação deve levar perto de uma hora (estimativa); as seguintes, menos.
   - Eu não consigo "mexer" no simulador ao vivo, só por testes automáticos e capturas.
   - Se ficar lento demais, a saída é alugar um Mac (Scaleway, ~€149/mês ou €0,22/hora). Aviso antes de qualquer gasto.
2. **O reconhecimento pode ficar abaixo do esperado.**
   - Os números do HOMUS são de símbolos isolados. Num compasso de verdade é preciso também separar um símbolo do outro e ler a altura pela posição na pauta.
   - Só vamos saber medindo com a sua letra, na etapa 4. Os símbolos de baixa confiança ficam como tinta, como você pediu.
3. **Paletas mais simples no começo.** Como a interface é refeita, as paletas completas da primeira versão terão menos itens que o MuseScore de computador. A fileira de paletas e as categorias principais vêm primeiro.
4. **Fluidez do zoom e da rolagem.** O Aria desenha a partitura como imagens. Partitura grande com zoom pode pesar, e talvez seja preciso desenhar direto na tela. Vou medir na etapa 1.
5. **Compatibilidade de versões na nuvem.** Ainda não está confirmado que o Qt 6.10 funciona com o Xcode 27 nem se o disco das máquinas gratuitas (~14 GB) basta. Se não der, uso o Xcode 26, que também está disponível lá.
6. **Som básico.** Sem Muse Sounds, como dito acima.

## 6. O que você precisa ter

- **iPad** com iPadOS 17 ou mais novo, e Apple Pencil (ou compatível).
- **Conta Apple (Apple ID)** comum, gratuita.
- **Conta no GitHub** (você já tem).
- **Neste PC**, só na etapa 1:
  - Sideloadly, ou SideStore (este só na primeira vez).
  - iTunes e iCloud baixados do **site da Apple** (não da Microsoft Store).
  - GitHub CLI, para eu criar o projeto na sua conta sem você me passar senha.
- **No iPad:** ativar o "Modo de Desenvolvedor" (Ajustes › Privacidade e Segurança). Eu te guio.
- **Não precisa:** Mac, Xcode instalado, conta paga da Apple.

## 7. Suposições para você confirmar

Minha recomendação vem marcada como padrão.

1. A caneta também escreve direto na partitura, além da prancheta — **sim** (padrão).
2. Interface em português do Brasil — **sim**.
3. Tema claro e escuro seguindo o sistema — **sim**.
4. Teclado de piano na tela não é prioridade — **sim**, fica de fora.
5. Arquivos acessíveis pelo app Arquivos do iPad — **sim**.
6. *(nova)* O nome do app não pode ser "MuseScore", que é marca registrada. Nome provisório: **"Pauta"**, trocável quando quiser.
