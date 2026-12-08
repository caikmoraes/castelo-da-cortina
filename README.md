# Castelo da Cortina

<strong>Autores:</strong>
Caik Moraes e Thiago Rodrigues </br>
Site para divulgação da empresa Castelo da Cortina.</br>
Portifólio com imagens retiradas de trabalhos já realizados pelo dono da empresa, Zelito das Cortinas.

## Tecnologias

Site estático em HTML, CSS e JavaScript puro, sem etapa de build e sem bibliotecas externas. As fontes (DM Serif Display e Manrope) ficam em `fonts/` e os ícones são SVG embutidos no próprio HTML.

## Como rodar localmente

O site precisa ser servido por HTTP a partir da raiz do repositório (abrir os arquivos direto pelo navegador quebra as galerias, que carregam as listas de fotos de `jsons/`):

```sh
python -m http.server 8000
```

Depois acesse http://localhost:8000.

## Estrutura

| Pasta / arquivo | Conteúdo |
| --- | --- |
| `index.html` | Página inicial |
| `pages/` | Páginas de Cortinas, Persianas, Toldos e Contato |
| `javascript/script.js` | Script único: cabeçalho, menu, rodapé, botão fixo do WhatsApp, seletor de modelos e galeria de fotos |
| `css/style.css` | Folha de estilos única (cores, fontes e espaçamentos definidos no início do arquivo) |
| `img/img_<página>/<categoria>/` | Fotos dos trabalhos, em WebP |
| `jsons/img_<página>/<categoria>/images.json` | Lista de fotos de cada galeria (gerada por script) |
| `scripts/` | Scripts para otimizar fotos, gerar as listas e publicar o site |
| `.github/workflows/deploy.yml` | Publicação automática da `master` no servidor |

## Adicionando fotos a uma galeria

1. Coloque a imagem (JPEG ou PNG) em `img/img_<página>/<categoria>/` (ex.: `img/img_cortinas/rolos/`).
2. Rode os dois scripts a partir da raiz do repositório (precisa do [libvips](https://www.libvips.org/)):
   ```sh
   scripts/optimize-images.sh          # converte para WebP e apaga o original
   python3 scripts/build_manifests.py  # atualiza todos os images.json
   ```

Para criar uma categoria nova, crie a pasta de imagens, rode os dois scripts e adicione o `<article>` do modelo e o botão correspondente na página.

## Publicação (deploy)

A publicação é automática: o workflow `.github/workflows/deploy.yml` (GitHub Actions) roda o script `scripts/deploy.sh`, que copia os arquivos do site por SFTP (com o `lftp`) para a pasta `www/` do servidor, que é a raiz do site. O domínio passa pelo Cloudflare. Servidor, usuário e senha nunca vão para o repositório (que é público) nem aparecem nos logs.

### Quando publica

- A cada merge (ou push) na `master`: o commit é publicado sem ninguém rodar nada.
- À mão, em Actions → deploy → **Run workflow** (só quem tem acesso de escrita ao repositório): publica a `master` mais recente naquele momento. Rodar em outro branch não publica nada: o GitHub bloqueia o job com a mensagem de que o branch não pode publicar em `production`.
- Só uma publicação mexe no servidor por vez. Se chegarem várias enquanto uma roda, só a mais recente espera e roda depois; as outras aparecem como canceladas (não é falha).

Cada publicação copia os arquivos, apaga o que sobrou (veja abaixo) e confere se `https://www.castelodacortina.com.br/` e `/sitemap.xml` respondem 200. O log mostra o commit publicado, os arquivos enviados e os apagados. Se qualquer passo falhar, o run fica vermelho e o GitHub manda o aviso de falha para quem fez o merge (conforme as configurações de notificação dele).

### O que é publicado e o que é apagado

Só estes arquivos do repositório vão para o servidor: `index.html`, `robots.txt`, `sitemap.xml` e as pastas `css/`, `fonts/`, `img/`, `javascript/`, `jsons/` e `pages/`. Nada mais (`scripts/`, `README.md`, `CLAUDE.md`, `.github/`, `.specs/`…). Um arquivo novo dentro dessas pastas é publicado sozinho; um arquivo ou pasta novo na raiz do repositório só é publicado depois de entrar na lista de `scripts/deploy.sh` **e** nesta lista.

O servidor fica igual ao commit publicado **só dentro das seis pastas**: o que não existe mais no repositório é apagado delas (arquivos e subpastas). No topo de `www/` o pipeline nunca apaga nada: `index.html`, `robots.txt` e `sitemap.xml` são sempre enviados (por isso aparecem em todo log), e outros arquivos da hospedagem (`.htaccess`, arquivos de verificação do Google, pastas do painel…) ficam intactos. Se `robots.txt`, `sitemap.xml` ou uma das seis pastas sair do repositório, apague-a à mão no servidor.

Não há trava de conteúdo: o que estiver na `master` é espelhado, mesmo que isso apague muitas fotos.

### Cache do Cloudflare

O pipeline **não** limpa o cache do Cloudflare. Sem limpar, os visitantes podem ver CSS, scripts ou fotos antigos até o cache expirar (e a conferência de 200 pode ser respondida pelo cache). Quando a mudança precisa aparecer na hora, depois da publicação vá no Cloudflare em Caching → **Purge Everything**.

### Tentar de novo depois de uma falha

Nada é repetido automaticamente. Uma publicação que falhou no meio pode deixar arquivos antigos e novos misturados até a próxima publicação que der certo. Para corrigir:

- clique em **Run workflow** (publica a `master` atual); ou
- clique em **Re-run** no run que falhou, **só se ele for o da `master` mais recente** (re-rodar um run antigo é voltar versão, veja abaixo); ou
- espere o próximo merge na `master`.

### Voltar para uma versão anterior (rollback)

- Abra o run da versão desejada em Actions → deploy e clique em **Re-run**. Ele publica o commit daquele run, mesmo que a `master` já tenha andado. O log mostra o aviso `Publishing <commit>, which is not the current head of master (<head>): this is a rollback`; confira os dois commits nele. O run cria uma tag nova, como qualquer publicação.
- O GitHub só deixa re-rodar um run até 30 dias depois dele (e enquanto os logs existirem). Para versões mais antigas, faça um `git revert` dos commits indesejados e envie para a `master`: o revert é publicado e marcado normalmente.
- O próximo merge na `master` publica a `master` de novo, desfazendo o rollback.

### Tags `deploy-…`

Toda publicação do pipeline que dá certo (incluindo a conferência de 200) cria uma tag `deploy-AAAAMMDD-HHMMSS` (data e hora em UTC) no commit publicado, por exemplo `deploy-20261204-153012`. As tags registram quando cada versão foi ao ar; o pipeline só cria tags, nunca move nem apaga. Se o site foi publicado mas a tag não pôde ser criada, o run fica vermelho com a mensagem `Site published but tag … was not created`.

As tags registram só as publicações do pipeline: a publicação manual (abaixo) **não cria tag**, então depois dela a tag mais recente pode não ser o que está no ar.

```sh
git fetch --tags && git tag -l 'deploy-*'
```

### Credenciais: o ambiente `production`

As credenciais ficam no ambiente `production` do GitHub (Settings → Environments), cuja regra de branch permite só a `master`: nenhum outro branch, pull request ou fork consegue usá-las.

| Nome | Tipo | Conteúdo |
| --- | --- | --- |
| `DEPLOY_HOST` | secret | Nome do servidor SFTP |
| `DEPLOY_USER` | secret | Usuário da conta de (S)FTP exclusiva do deploy (codificado para URL se tiver caracteres especiais, ex.: `@` → `%40`) |
| `DEPLOY_PASSWORD` | secret | Senha dessa conta |
| `DEPLOY_KNOWN_HOSTS` | secret | Chave do servidor (linhas do `ssh-keyscan`), para não entregar a senha a um servidor falso |
| `DEPLOY_PATH` | variável | Raiz do site vista pela conta: `www`, ou `.` se a conta já entra em `www/` |

A porta é a 22 (padrão) e não é configurada.

Para trocar a senha (ex.: depois de mudá-la no painel da hospedagem):

```sh
gh secret set DEPLOY_PASSWORD --env production   # pede o valor; nunca passe a senha como argumento
```

Se o servidor trocar de chave, as publicações falham na conexão. Gere a chave de novo, confira que ela é a mesma que o seu `ssh` já confia (`ssh-keygen -F <servidor>`) e atualize o secret:

```sh
ssh-keyscan -p 22 <servidor> > ~/.config/castelo-deploy/known_hosts
gh secret set DEPLOY_KNOWN_HOSTS --env production < ~/.config/castelo-deploy/known_hosts
```

### Configuração inicial (uma única vez)

1. No painel da hospedagem, crie uma conta de (S)FTP só para o deploy, com acesso SFTP, cuja pasta inicial seja `www/` ou a pasta acima dela. Use um nome de usuário diferente do comum, com 8 caracteres ou mais (o GitHub esconde esse valor em todo o log, e um nome curto ou comum esconderia outros textos).
2. Grave a chave do servidor e confira com a que o seu `ssh` já confia:
   ```sh
   mkdir -p ~/.config/castelo-deploy
   ssh-keyscan -p 22 <servidor> > ~/.config/castelo-deploy/known_hosts
   ssh-keygen -F <servidor>
   ```
3. Entre com a conta nova e descubra o `DEPLOY_PATH`: se aparecer a pasta `www/`, use `www`; se aparecer o `index.html` do site, use `.`.
   ```sh
   lftp -u <usuário> -e 'set sftp:connect-program "ssh -a -x -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$HOME/.config/castelo-deploy/known_hosts"; ls; bye' sftp://<servidor>
   ```
4. Crie o ambiente `production` (Settings → Environments), com "Deployment branches" limitado ao branch `master`, os quatro secrets e a variável `DEPLOY_PATH` da tabela acima. Pelo terminal, cada secret com `gh secret set <nome> --env production` (o valor é pedido, não vai como argumento) e a variável com `gh variable set DEPLOY_PATH --env production`. Não crie esses secrets no nível do repositório.
5. Antes da primeira publicação, rode a publicação manual com `--dry-run` (abaixo) e confira tudo o que seria apagado: a primeira publicação apaga das seis pastas tudo o que foi deixado lá pelas cópias antigas.

### Publicação manual (alternativa)

Use quando o GitHub Actions não puder ser usado (ex.: workflow desativado). Deixa o servidor no mesmo estado que o pipeline, mas **não cria tag**, não confere o site e não limpa o cache.

1. Instale o `lftp` (Arch: `sudo pacman -S lftp`; Debian/Ubuntu: `sudo apt install lftp`).
2. A partir de qualquer pasta do repositório, veja o que seria enviado e apagado, sem mudar nada:
   ```sh
   DEPLOY_KNOWN_HOSTS_FILE=~/.config/castelo-deploy/known_hosts \
     scripts/deploy.sh --dry-run sftp://<usuário>@<servidor>/<DEPLOY_PATH>
   ```
3. Se estiver tudo certo, rode o mesmo comando sem `--dry-run`. A senha é pedida pelo `lftp`.
4. Se a mudança precisar aparecer na hora, limpe o cache do Cloudflare e confira a página inicial e o `/sitemap.xml` no navegador.

O script sempre publica a `master` do GitHub (`origin/master`, buscada na hora), não a sua cópia local: o branch atual, arquivos modificados ou não versionados (como fotos JPEG ainda não otimizadas) nunca são publicados. Sem `DEPLOY_KNOWN_HOSTS_FILE`, o `ssh` usa o seu `~/.ssh/known_hosts`.

### Testar o script de publicação

`scripts/test-deploy.sh` testa o `deploy.sh` localmente, publicando numa pasta temporária em vez do servidor: confere o que é apagado e o que fica intacto, os caminhos no log, a recusa de commits fora da `master`, o rollback e o `--dry-run`. Precisa de `git`, `bash`, `lftp` e acesso à internet (busca a `origin/master`); não roda no CI.

```sh
scripts/test-deploy.sh   # imprime PASS/FAIL por item e sai com erro se algum falhar
```
