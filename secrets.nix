# agenix recipients: maps each secrets/*.age file to the machines that can open it.
# PUBLIC keys only — safe to commit. Private keys NEVER go in git:
#   /etc/age/<Host>.key       (root, mode 0600 — system agenix, age.identityPaths)
#   ~/.config/age/keys.txt    (melody, mode 0600 — home-manager agenix, age.identityPaths)
# The same key file lives in both places per machine; the private key is the one
# thing you copy by hand when a machine is (re)installed.
#
# Adding a machine:
#   sudo age-keygen -o /etc/age/<Host>.key     # on the new machine
#   age-keygen -y /etc/age/<Host>.key          # paste the pubkey into `hosts` below
#   nix run nixpkgs#agenix -- -r               # re-encrypt all secrets for all recipients
#   # then install the private key in both places (see above) + rebuild.
# Editing a secret (any machine that can open it, from the repo root):
#   nix run nixpkgs#agenix -- -e <name>        # $EDITOR, then re-encrypts
# Adding a secret:
#   nix run nixpkgs#agenix -- -e <name>        # creates secrets/<name>.age
#   # + add the "secrets/<name>.age".publicKeys entry here, + wire it in
#   # modules/system/secrets.nix (system) or modules/system/hm-secrets.nix (user).
#
# Contents conventions (see also README.md):
#   *-token / *-url / *-key / *-identity: raw value, one line
#   llama-swap-service-env: `LLAMA_SWAP_KEY=<token>` — systemd EnvironmentFile for
#     the llama-swap unit (its config uses the ${env.LLAMA_SWAP_KEY} macro)
#   opencode-server-password: raw; the `opencode serve --service` unit provisions it
#     into the service state via `opencode service set` (ExecStartPre)
#   m2-git-identity: the M2 GitHub App private key (.pem)
let
  hosts = {
    MelDesktop3 = "age1pq19mjm943uptmrnx84lzxp06qpz9w29gh946curpj4cju0n3rtmywxpftnygdkqeqdusdcx2am854x9yz5c53sxaeaagdx2cefhqvj0y9zwj093sv4kx7quzcgda48tchuf9dke2qmk4tskqak6frq0fa3ckzhntxkypydvaa7e8frkq2rsahujzu4hj97gg7f4z792v0u288r8ffzy6vjgwfd357rsquewkpf2wmk6p080pfshefuzqfq8ytcq4fcg2rahk9wl0a3xz3q37kaxclx7j0hg6y536dge7ncwfwurjrtg5ug9ved0xytkttv2muudykhhd6wfx269mwfsn3fsajhg8tnhp3sxsefs8vsc9z933ccc68rtgzppqq2f42ukydqwnv0p05p9dcu959fjmr5h0y2t8pzy4k9tv58yztr6mccy9lyp7mtxrrm43zmks9vgwuh5xsgfe0mjjkrqqn5zy4emnmt75kvwtzj20pgrzdkud9a397qc7vktp57y2706d4gea4p8rf600g2yhv88jms7wq2j2veshghc0aph8qws95zqp2s36uq6n9pdrny2hq6kq2u5j340zch2d286avcd9afgxpm7ktg9u5xd5qfrz7sxwhkc8qg5kk4rukgdp6zczznvdd60dlyf2cc3jwqmtp20vtgtpmnvxhttrxgsczr63mkknajsv3k4r9tvygud62pc2yj2jpt4cwagaa3zqe2qzgraxftduxxx87d026vmsx5je33rrt4qjr650xu2a6fqx38nuqdp23fvr7z9tea25r427rs9fp2nmykdrx2zlgfwluge23nzh9y33gte86ck9j7z43jsa483x39x79f25rf2kq0jjgjgvemeyshaafu5r66k0avhvx6kuqqtyurxcggtanspeswjl7x637gajpuf85npm9z92ykxx9jycme6a26t5qg2zl4hzlwz4u6dvgrny6vdf7ynd6jzek4rzdyywsl0wna8dfh4wejc2pfqj5k5kl2snrh4xp37258tzdawhvx99c2ucuudjnywjvxdm93nxg8jxp8rscxyqt55e0hesd3jln7x4tu22aa2xgtvf68vh3qxvn9zuc8ffs5d2pxce59dfx08z9yj9dm3q639snnxtjx42qurrjfefqnaevc4uffxzrrvuzf4rpmmyh80zrkwfa6kevvjw4rgmggy4yq5drtm6c5wnw6slmdzl0v5ur42euskvgvmknc05yxvcg6qd9wn7nz82vrtrmz02zgvxms5jtxf5y5vc383pqfk3cazfg97uup85d6p4vyh4yvevyxg7xlzqwfn5zzw4yrfjh9s96yye0kkrykesdlptryunu4wv772vaf2cmwegnw0u2kfsm22whegxqcvs0ym4fv6ueqtaxrf6tdzlsv7cu875pjchcr8elfxzfvz92y24242dk288njpzteyy8wr2ed62zgp5urdevf60r2880pex7qrwxnylq775sklydmdm82nprw8f9qdktm8hcsldmnepkt9r9zw23ll2e0nfftq9hs3wxl9tqc6qw7hwmd7qpxhgrmc00yxx6hz3c5ru39x3u2s3rqj2h7q4wyr3jrj972nn6u5my3cnd8qreyu9spu2esylvnrvwjtuny02zegekhqengp4nxqrvr2es3hpgdyxp3aj6hp59nra2sxxkqspguu9whhpcx0xzsgdnkrttvtndj6gtslqv7jcjjh43fp8d0k0kdfv6lev3lk5pfd0eqwd6n589fv755qjnlw3a4c2mzn4wudpvsxuq789a2tj2yw7ns8760gvawf96xve2z6cftqp3lvfm4xaey355f9ydyr5kdll3j9a9cevcy67z72h0ekl9p7d3s0erl5xnt8n8s479mhzusvkum9dytaq8quc27r9hyrypa45rj";
    MelLaptop5 = "age1pq1h7afdvpmyptdpttm8zs2l2z2v7m9vde55cvmsyx3ljyr2qdygtyv2rmu923tghu3zvsg84af8fjfl0q58wyjh2v95k6japtxjcvt5j52xk8ykfk2zdstgpwta9qzt4y2xs7wxhzp5eyjmajgw2acvuxregkms90y2a5epuk9ahqeast2nz8cv00ng9y2894jqqkgy2jkggt4swq63yx5ljn6adg3fyyp3apwsflhd9mk2qtjjcqh88z246w0p97mp3s6vzp5w65v7xl83mhunwxegxux9fczujcrqwm9fhzfy24cl3lnt4raewct7sc4yy33e0gfuw0wfg4uucst3cehkmqq3t08kwz9w5ytfg2vknphzrfrts9je9renaus46vgmaq54vwr53d9qkm6n9pa7wdzh3nzzl485vcdwpgznqgewuy33xcm9wy8yf2dmj9e7zkdz7694kfvtlljvklyvwfjegv2v5zvj9qcgsve4nw9j4j8zu4v9vv6s5tsnjacjqpk5fymuceqf9d30zlnrs4wqtg2tqzy0d4rgfm8dqeu9vdt2qcjzcc3ue3jpcsgn5zt538xe8upgj0jy7wxr5utaursh2rhk9hh2vjpdgyeyzszddp5rjpa3sq8w3ylmjrgd4z5mp2qtzcxpf2jrvykgu44g37tx03tsyjsway8k6y42yzc5z536xa58c6eesy5ces5mtxgd8w990ch0lmqp0jzmxul87sel7cpy0m3whafsnr7wkdjq46qnht8au8e0d03sdlqmvawl5aj6a450028dvz0snwwpqz4m9z6fzd9ey45njcnzky09qupls55myamzcf2dlcz4pvnytyedxf3p6zvqvlpc25gsuj4w2cwyv53lw2r58sk2nnw0qggxp0qxmpaleckqyezf8s8q4q9glylldfa7qemyte6yudvs3582n88r657mceettmfqpjmn3ktjuagdcuxuuf9s2gk02dshxyu8ykdfu6rxdmrk5wvj8wd0jfe09d4ns2ygeyvs83c3c0xy60kex5mu4gzj3j9h4h44wsz0dtrtysdadxd5yfy0t6uq4vp437duxey28p4cmn4jugyexpfxdsswz7fw37qc8yhthny55nswf6mgz5x3yymrdt5k6k5jdd0hq246gerq42kv4u8ww0t8fvdsjz4sus9v6c0jdur5cn6hmv30zv0veg2fgqa9t5r398y56jnhyyvrda7tk65hum6p84es97zfdg02a0zjpjlaudj8n0z3hxpza4a9ql5h568erc5x76qkwzlydsmujlvp4k88adn9y0gtkktv5jhx2j3rsz4sp3837ee29zkxs3xuzd44d3vwy24u9dtvvl3t3dydqqqhswrluqulah8syhdyfpujh8rv4yevl9x6fm8xr0rs39a73cxsff6qag8xqkyk3452z3kyul5u24uq65nqh6q3ggpju4d89ykkayd4v4pamlen26vjq7nuf0hdaj322aklyzyy2wjntcq5xvmk5qkqeumat74jqlxfwwx9y8gzdu2je688rj20p0r28xalq7y35m4rxfcclq8wpymeyrqhqw2gemp9vz6pvg8vpw75psfsfvgdzkrhwuf0j99kwqx93c64j584y5ugvq2h499ra48e05lj8r7zw5g8agv8d8200fx49w0wsflme5zpn526p05phvyc2cdrqkfm44emhwtkmt2sru85rhvuavfscsfwhyt5a8y5qgpvs3458pledqjc7qq4t8tw98leqsrc5xnx6n3a6mrsgej2lqq5tcl6tqgf7g0auqk7a0cvgs7qk8qxfz49nns38tujp0klkwyh8pdl7487hktm6g2dlg6ddp96pv7006ufe5hr3an9904ju9mxvntfqdj38jhjy0pjkjymjzqqr4m6rfnzzcspv35a63q";
    # future: MelTab1 = "age1..."; MelServer3 = "age1..."; then add to `all`
  };
  all = builtins.attrValues hosts;
in
{
  # opencode / MCP consumers (read as {file:...} from ~/.config/opencode/secrets)
  "secrets/home-assistant-token.age".publicKeys = all;
  "secrets/ha-mcp-url.age".publicKeys = all;
  "secrets/llama-swap-key.age".publicKeys = all;
  "secrets/opencode-server-password.age".publicKeys = all;

  # llama-swap systemd EnvironmentFile (system agenix on the desktop)
  "secrets/llama-swap-service-env.age".publicKeys = all;

  # M2 GitHub App private key -> ~/.config/m2-git/identity.pem
  "secrets/m2-git-identity.age".publicKeys = all;
}
