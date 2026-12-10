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
    MelDesktop3 = "age1pq1ntp6fd4vvzg6kekrvdltpes9vu6sdyrypm8f2sawd9xwd4esnhgss0fskr46pxl0xfrvd9f7t05chmp5jy0tx4qfsy732cy6tm59fqhjfypp329yhduu8afyzqjgmehh4xfg3r8m8y3f8fas993tf5dpgrs393czft9nrjtm73nt4gvssrtz3rpxtymga55vq833pfx5xdfjzhvxw3n64a45fw9pv5n48trhnqdmqfrzmkyh67pulv22tfsu42d0qc5n55nsanjgv56x0rckjpglfdjnfmylaqm2eyck83lx2tqrzdhqcymq4gz63t2v2u4448g8vx9j3p22fhcc2qwfjyzvyuwasga7jvwx0jefhfurd2nz8fy22xpl5y9wm9ruqqyvc6kh8xdnjesr8vsq9jf2acx2v4at22060gnmfw4wp7vjpv5czuma4gwl22d86pseqr6eaf8c2v894g3kxfhtj4gacrztrm563agy9gt37zxvdcvud77x4egunya2jpwun0zupqte89xyv8rtsq7rja4pmdlxzhrtq5vuvfpv0m0ehzezw0ry5zeevz64g5x8hn9tc4s0sur7q2q0ehtqp0hqghuw3f64fg4sxd9jltv3n8mg4l82gglrexy3uffateyxc6ttnfvhcp8r830w37pfk9pgrzqj8n049gw4nvrnf6ddd04ktdv2fk8srgg48xhjvj59yxdz9dd50llf9glduqqudz2xqzzmlthmrervevwvfsctexvt4rdu282x8jxk5prsuqmrdd97585jyefewsaxwy2g6z8646720znmgc3zzjkucsc6xj2mj99rsc4hkfx9n8akvw4t4vs722ghvmymc22fz34nj8wcsdlxryfcf45umhsjhwv4ycrjg2xlyz4rq5dqdadhkluxpr6y0x2ghad486a5r83vtm8ydqvz8g92ff43p0ptvv4vkq0kxq4g5c426qvfgaaq00s3psv7g6ud2628f9g8nkgvfuzfwlf89p475j2v7vgyps4t2azxp0sa4yxpjyfwmaux84a2jt9nzt43h99mqc6fm2pprvp65rlr4qxyvntg7y8g69z3fl3gdsqg5f05nvkdd2zj5ctnxentu58904x6033e5ggalezuehgm88shtrajs0a3tj35njxvf5u44e5gesj5d9xcs37vct9gtcprlu7ec9lmpxzwwz0vaws3m692ss5zgsvpjxfrlygvvjmg98skaj3msdq6xy5nvkwv2q54amsshr2zk962r9pku9unun95la2sa3ek5zcd2f7t2dafcjv36pnssqq2kd3n0sje4s9rhfem4eafpqnsztnack8vc40lnnp8zdqku8g3zuam2a34v6u8ucyf2zsmz6pfehjaz8tw27l7e9fpuzghjr6qrm2e4sdcupd9a6c78dzkjeu3shkevjtfxhqr3j9vpvjtuzkq84w98zv2tq3d999qytphzdfgg55c3txdy6t74vglj0jnk4n2zqtgdjhgfzzv9qdkjvvj4lhkstc4z59sy9qkvptvfrv3xf9fkfqkw0h0grzm9x2u3xcryeautfe3fr5ph95nqxdp7y4usa6ug364wnp2hxp6uk6krsmj466vxmc32x8llykc36f6m4arm3g4s33y4stjqwd4h5ye5m5ntq2rjmzpghh58xmm00qzgz44q4382ld2q8w6jx0psj3srfzxrgt5ngq2k506ud2zxv29u64c7v7kegadrgx3rjj8hpx93yq5tndx435asvy3hzfk06erkh6f4evg832wc4wa2pegd570rp7xgsmykfjsxtgttdl7q23wafy5v62cajqu6qm8fwchu8yjhls48dwwxq84tj4nxlxcj96xkndgu54g90cwspejvulpm5lwgc02g9rfjxllheyw6zrcpxjgrglxpzjk";
    MelLaptop5 = "age1pq1wmesvucu8a7xycfuzgugq8plr4n54us6k9w5yrzng5z0tyzrdenmf6yhryw39gv77v8vxqvupx9z7jz5e8dlhyt4cw4cgazm9642get6neszc5d3fy83pee2ul4kqw9ggcek2es2uyczx5f78f2yup0zqedjs9gey40xauz9835x52j93t36djyh5jt5msmy8w4u3kjr23r04qq4hy3rk9as69x8umj5eevpkt0gye52z5ujs3ejrrmgwnz80dsulvf44ca6vd5r67ujj50p2kk0xf2s25f54lj6m4rs2yeed08rly5k7seezwqtug030d6a4npq5mp83et658usd47k38u3jynyuf0a0wwylk64c5um833256l00jfs2pvsa44t720q25hrsldu49hjlya0zx9py3z60x5xz7e9zgp8tjtsz89mcd9mzqt2dv2l6264mqjgtfn65tgyflunypv9e9gwx7v3ztft549qhtf6jv8gk7xtnwcnegttygd42f8hwxqh2dayxf993yf4vh4qt60zgzww49wnk2me6lgzxc7rer6tt8yxhq8qah93xznucdx8e3s3x7h8gg5qzgj0c5zsqkxmyagejy354fs8ud4zy9gu0x8nkn6qqenhhgev35uwdnnrr632y2f6es6pe88lrp64n45njx9swe86jesvg5dwte4smt4yxth8yjvnxux6v3w6ucekxtxquurh3p38znatqxwk0fc5vudmnkrfjccf92mc75qtheeap72ykj3sx5ksyxvmss4g0aa2jq5ftjmecfzdq77t2u8w7zct2q4uhwa2rmem3j9pskhucepzhxdmnrnf43f4yxupuzzazr9y8kr9p8qjgcyzk7grg5y2ppz2nr9kcwff30cac75qyjrnykrh2pz494cuw5wv0df6z6ljmvw8hg96xr8jekltvwkshjd49kzz8p9z9a4f0ny3fw4pl2lavuywqfd47annjnz3kj0cvsl6dcdq2tvvpw5cwkyrsaxs3wtaqja8pg6ym57xk3w803xr5gjspmduqxf3rc08z92czrngjws25cf6d9cszuuttpcepz74gdpy03q60vxrm4hf0ekvsvg76dtk7dax0t557kahnd07xe3vst822q60k7vfeyfkz3zx5xtpe2p8dzs93vfrd5sxemwdcj0eqvp0n9kvz7gxpaxn4z4m2hlvcwnht3cu3t9z82ljnyyx3y9kxsq6nxm3rqxxp8wfkk7ldrl67ckj6mqgqaeudtwx2dvfk5m3ssszwdmfvxqr2z3srzc53vyswj0h7ynvkhgmx7vc0qpr5h5qykl2tgpydwrf26tnhy7cwurjkwn92ym6ues59cch5xwkjc3fegmqjvx9tfajqm9v49vnnpcsj56t9cznzsu99djke487j6uecx6wsdkt0aznxjk3tukszpevve88jjy2x66f0s06n3xh49seky8ykdg80spgake45884hf43ugwu0ewwyltjeua48ahss2csxnzf2rxdu5ggngl4xmqeqjc5k2rs2f5vnxvzak05knr8cdnawse7234v5ngpu5jfyzw88jug5v8m4mxqx7cj0vxrjuh7ydutqujmr7gcm699pv73fg2kpjcp3zs4mezxzrd86475hrt82l822d790699z43r8w5ntgr8sdmfazggkkn4505jtedj52h6ppvxtv7k8jwgdvp54w0t9mnk0rhdqry0q9fzuca4drw326kdw0vy0pzscvapatvpg8aztg6089lf8x404xw9jt3j4n683zgm5hq7dq34cyncuyp4rmfkvp52xllazd74csgawa8ktqxnq49sgmegf5n56rr0cepnl3zp3r5aypxsx5kthn3pxt2fl9qzadpa0vt2l3k2e3zfpmcll902gv3dc4sa2s5z5x2vz55gvq3y";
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
