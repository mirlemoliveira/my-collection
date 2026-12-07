# Minha coleção — como colocar o site no ar

O site fica na pasta `site`: o `index.html`, a pasta `lib` (o reconhecimento de imagem) e a pasta `templates` (os templates da busca por foto). Sem configurar nada, ele já funciona salvando no navegador de quem abre. Para ter contas (cada pessoa com o seu login e a sua coleção), ligue ao Supabase seguindo estes passos.

## 1. Criar o banco (Supabase, grátis)

1. Crie uma conta em supabase.com e clique em **New project**. Escolha a região São Paulo.
2. No menu do projeto, abra **SQL Editor**, cole o conteúdo de `supabase.sql` e clique em **Run**.
3. Em **Project Settings → API**, copie a **Project URL** e a chave **anon public**.

## 2. Ligar o site ao banco

Abra o `site/index.html` num editor de texto e preencha no começo do script:

```js
const CONFIG = {
  SUPABASE_URL: 'https://xxxx.supabase.co',
  SUPABASE_ANON_KEY: 'eyJ...',
};
```

A chave anon pode ficar no site: quem protege os dados são as regras do `supabase.sql`, que deixam cada pessoa ver e mexer só no que é dela.

## 3. Publicar

O jeito mais simples é o Netlify: entre em app.netlify.com/drop e arraste a pasta `site` inteira. Ele gera um endereço na hora, e depois dá para ligar um domínio seu. Vercel ou Cloudflare Pages funcionam igual.

Depois de publicar:

- No Supabase, em **Authentication → URL Configuration**, coloque o endereço do site em **Site URL**. Os e-mails de confirmação e de troca de senha usam esse endereço.
- Por padrão o Supabase pede para confirmar o e-mail ao criar conta. Para desligar isso, use **Authentication → Providers → Email → Confirm email**.

## Busca por foto

Funciona no site publicado do mesmo jeito que na prévia: o site recorta cada card da foto e compara com os 2.053 PCs dos templates. Na primeira vez ele baixa cerca de 40 MB, e depois isso fica guardado no navegador.

A conferência pela IA (cabelo, pose, objeto) só aparece quando o site é aberto dentro do Claude. No site publicado fica a comparação automática e a confirmação da pessoa.

Para trocar ou acrescentar templates, troque os arquivos da pasta `templates` (cada template tem a imagem, a miniatura e o arquivo `_emb.json`) e atualize o `templates/index.json`.

## Levar os dados de teste para a conta

No site de teste, vá em **Ajustes → Exportar backup**. No site publicado, entre na sua conta e use **Ajustes → Importar backup**. As fotos são enviadas junto.

## O que vem nas próximas etapas

- Etapa 2: compras por CEG, com valores, frete, taxa, lembretes de pagamento e status.
