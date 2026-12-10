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
    MelLaptop5 = "age1pq1ut59ju69q9y08qewdfr9yy9dfc3gcgpthwkst8hk4ywaccq2jmyrvdnv239pv5agfw9upjcd6dvkqcfcqctmt8sz7p9ajkv589vxngdpcfqqyh7a4pym7kcxcqdx8kcfxtzlg7s09svyj49kfg2szw4vswtdgeehlp42l9m3pnkfx3zeyg0q03hhcka0ly9hesg9mu653m892ul2jpv2z8xyf6rfn2vqxqscj3e76q2e97y69mytqn4uyll42d5drphjus636kg6evznfeer507cdpmdk7a0k3esstv4tk805tv2af0mlgytpwj36jwk0yge9n6td3hnwjuml63n8drn3smyk4ulnf7e6ymqw46zjxcywuu2hncjcmqw2940vzsha40jxgqe26564grhrfvg9h6vf8uzkkvhq7e88xmcv5gxtn9jsv76pqaspj9zt9m0gv3a5ler7hdm54kmp9peksmdn23u383v8v82euvcz9kh5eknc2qm2463yxlzgmqjqmzpyqen236uqhnnc6464ztpvq2vdy2qedt7ena8yymk3ausqs6g7hz4m6tux8g48lwrcs67255ls0pu3eaz0hpjgrj52cuukmlac9a7g772v2qnf6pvcq8p2pcgg7hlrf5u98vc0y22w02ecuqugyttnxest2zzx8fr0z7r9vaerpd79z2vc5nj0fak8ehfy6tx2qawjygzj8zxrhxvy09s0sr0dpwv79k9jzuk5f0nt209wllzxjqpv32dx22spdl40ehdsmq3a2je7pt3vy4s092f59y0pwnw5arwk647frtc5msgvucrs73gckk9vjjm96agvxakjhs23rpwyuwprjd4rdz4lqfj0cqrs58glq2vjfxxsnax20mrrrz9ses58dfw7swy8unxsql48fk8vr76x7fju2fd2q39ppj2w3s73gnd64rr07dgdlp29znsd5k39d4ufs6yw7af2s6eraszxm90gwjgljrdkqm28x5565lhelpt4wznpdvqnnzw8hjy4s6g9ufpq0t57j8qvnz397nhfkz2paxmzf00qn8wpe5g93kx3znyh8mzzhr2zvhqrxaguj53f399fwkf2n7nuauh3hr9c3syrm0cx5jvst4av452fvy6xnfe427svk8cz9vyvq77sxu9vd6vaul5qpf7yrsa2xj9nesjgyup2ctfywm258altydjpux8aay3a2c88qedgfzpf9za95rl2t6ckdgmtr5lwrxz2zn57f9h9xrf9k8qv8wxf20zv4xvd2rtu8k8sma6qseq22kl3qxjkpnu7tgtesc3yc62ptc9035zefv2yeu4fz084rvn9gl3rrrl3j4flczq95wq4mle996k32cssderft33gjq6f7gtx3k3ryqqu7p3fak2gzrxgvpmkandxdcgnh9xndd9pw4cxs05ss7pxj5w57asn5egp4vsgf7xx0qttq45t7797cshg37e46p4quxuzqds5zmtlzcxsa925wl7yppdh2q5e5td76emcwxn2jkvt0xs8w46meysap9fgpmpen78d9yxvfx36cfxly2kppj2gmrhqe92pwattzcupd79arxetp4stsqwa092hvfzty38rz2c9s7pvw5y6a2khcpz5yrq9yjz2q65gt3rlpxcgzvhevq3scfkfwrdrpl9ggqlruv29jf9etuh3n7m53ecz6e0t5rxfhzuesvjqd8rdqe06qf0s259cusztrk5x6vu2sp5ywwutxzdwka45zyzn9q9wgpr65yrl3aqz8dn8a2t9rvmykv5p38pdunsapm5c5atjjmjqq9ug4x2zzpzm8a7xckw46z08rkqu6ugt8g29sdx7l8up7wfr2a686trtl6xhqtf53244g5c2qk74r7ztjdlg0pjgkg43jqzmrj7ue4um4zrds8kwrwf";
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
