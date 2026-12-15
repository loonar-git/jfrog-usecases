![Loonar · Plataforma JFrog na prática: do commit à produção, com segurança](banner-loonar-jfrog-usecases.png)

# Consultas de rastreio

Consultas sobre as propriedades da regra de versões (`app.version`, `image.rev`, `base.digest`, `lock.sha256`, `vcs.commit` e `rebuild.reason`), gravadas no `manifest.json` de cada imagem por `ci/publish-image.sh`.

Situação: as seis consultas AQL abaixo foram testadas num trial Enterprise X em 15/12/2026 e devolveram as imagens esperadas. A de rebuild só devolve algo depois do primeiro rebuild (seção 7 do `docs/demo.md`). As consultas OneModel GraphQL ainda não foram testadas.

## Como rodar

AQL pela JFrog CLI, que usa a autenticação do `jf login`:

```bash
cat > consulta.aql <<EOF
items.find({"repo": {"\$match": "${P}-docker-*-local"}, "name": "manifest.json", "@app.version": "1.4.2"}).include("repo", "path", "property")
EOF
jf rt curl -s -XPOST /api/search/aql -H "Content-Type: text/plain" -d @consulta.aql | jq -r '.results[] | "\(.repo)/\(.path)"'
```

A AQL também roda com `jf rt search --spec`, num arquivo spec com o campo `aql`.

Numa instância compartilhada, a AQL enxerga os repositórios de todos os projetos, e os nomes de build (`pyapp`, `pyapp-image-rebuild`) se repetem entre eles. Por isso toda consulta filtra os repositórios pela chave do seu projeto, `${P}`. Com `cat <<EOF` (sem aspas no `EOF`), o shell troca `${P}` pelo valor carregado do `.env`; escreva `\$match` para o shell não mexer no operador da AQL.

## AQL

### Imagens em PROD com uma base antiga (anexo F)

```text
items.find({
  "repo": "${P}-docker-prod-local",
  "name": "manifest.json",
  "@base.digest": "sha256:<digest-antigo>"
}).include("repo", "path", "name", "property")
```

### Todas as imagens de uma versão do app, em qualquer estágio

```text
items.find({
  "repo": {"$match": "${P}-docker-*-local"},
  "name": "manifest.json",
  "@app.version": "1.4.2"
}).include("repo", "path", "property")
```

### Imagens geradas por rebuild

```text
items.find({
  "repo": {"$match": "${P}-docker-*-local"},
  "name": "manifest.json",
  "@rebuild.reason": "dependencias"
}).include("repo", "path", "created", "property")
```

### Imagens que usam um lock específico

```text
items.find({
  "repo": {"$match": "${P}-docker-*-local"},
  "name": "manifest.json",
  "@lock.sha256": "<sha256 do requirements.lock>"
}).include("repo", "path", "property")
```

### Imagens de um commit

```text
items.find({
  "repo": {"$match": "${P}-docker-*-local"},
  "name": "manifest.json",
  "@vcs.commit": "<sha do commit>"
}).include("repo", "path", "property")
```

### Artefatos de um build

```text
items.find({
  "repo": {"$match": "${P}-*"},
  "artifact.module.build.name": "pyapp",
  "artifact.module.build.number": "<número>"
}).include("repo", "path", "name", "sha256")
```

## Quem usa uma versão de biblioteca

O Xray responde isso melhor que a AQL, porque olha dentro das camadas da imagem:

- **Impact Search:** pesquise o componente, por exemplo `pypi://urllib3:<versão>`, e veja as imagens afetadas.
- **Threat Hub:** mostra as imagens atingidas por uma CVE nova.

## OneModel GraphQL

A estrutura exata do schema precisa ser conferida no playground GraphQL do trial antes de qualquer consulta entrar no roteiro. Registre aqui as consultas testadas, com a data.

| Pergunta | Consulta | Testada em |
| --- | --- | --- |
| Quais imagens em PROD usam a base `<digest>`? | a escrever no playground | |
| Quais imagens contêm `urllib3` `<versão>`? | a escrever no playground | |
