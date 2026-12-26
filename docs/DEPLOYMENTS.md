# Deployments (BSC testnet, chain 97)

The first section is v2.1, the code now in this repository. The v2 seasons below it ran the earlier build, with tiers and without on-chain funding confirmation.

## v2.1 end-to-end run, 2026-12-26

71 checks passed, 0 failed (`scripts/e2e.ts`). A 15-minute test season with our own wallets. The run confirms the pool funding through Zama's relayer. It does not exercise `recoverPool` or the reveal deadline; those are covered by local tests only.

- Season contract: [`0xd1e8646ba79c63fc7fb85632a5cbb6fd9884b216`](https://testnet.bscscan.com/address/0xd1e8646ba79c63fc7fb85632a5cbb6fd9884b216) ([source verified](https://testnet.bscscan.com/address/0xd1e8646ba79c63fc7fb85632a5cbb6fd9884b216#code))
- Revealed weights: flexible 610, locked 1269

| Step | Transaction |
|---|---|
| 0 setOperator operator | [`0x0b92457b0dad18e19de540f364e2b832f3b3dedc245ddde0327ead015946213b`](https://testnet.bscscan.com/tx/0x0b92457b0dad18e19de540f364e2b832f3b3dedc245ddde0327ead015946213b) |
| 0 setOperator A | [`0x799928271b7b6afb96d729342d0b15833151d2370ecd2508fdaba2edf8438751`](https://testnet.bscscan.com/tx/0x799928271b7b6afb96d729342d0b15833151d2370ecd2508fdaba2edf8438751) |
| 0 setOperator B | [`0xcfea58ffcf4e566b05c1f8e2d3f622a026a79e67e87efea06ef4abf373d4702c`](https://testnet.bscscan.com/tx/0xcfea58ffcf4e566b05c1f8e2d3f622a026a79e67e87efea06ef4abf373d4702c) |
| 1 deploy | [`0xcfde0af8407bdcfb9a7ce2c0251c8c1841dd9769d64e9425218330f82882fdac`](https://testnet.bscscan.com/tx/0xcfde0af8407bdcfb9a7ce2c0251c8c1841dd9769d64e9425218330f82882fdac) |
| 1 setup | [`0xf6281dae6ef37bebaa2229dde9214f035ee554a8afc1e9ebfc4ab6d202c62a96`](https://testnet.bscscan.com/tx/0xf6281dae6ef37bebaa2229dde9214f035ee554a8afc1e9ebfc4ab6d202c62a96) |
| 2 fundPool | [`0x855ec81cd67052da06e87fa867558764209357226c624a3344fc3b9ef99946bc`](https://testnet.bscscan.com/tx/0x855ec81cd67052da06e87fa867558764209357226c624a3344fc3b9ef99946bc) |
| 2 confirmFunding | [`0xd4963daea3a4f58af19ad4ed69f1bb3eea876295cf0759a99f42fd6e5a8b354c`](https://testnet.bscscan.com/tx/0xd4963daea3a4f58af19ad4ed69f1bb3eea876295cf0759a99f42fd6e5a8b354c) |
| 3 deposit A | [`0x5efcb6ecb42159ca088bc0c2d7234fdb121311f299645c72b4c9a2c92afa246a`](https://testnet.bscscan.com/tx/0x5efcb6ecb42159ca088bc0c2d7234fdb121311f299645c72b4c9a2c92afa246a) |
| 3 deposit B | [`0x8c7a7d57212546bff70cd5518ff38523a3d8fac61011108ef7ece134931cd4ba`](https://testnet.bscscan.com/tx/0x8c7a7d57212546bff70cd5518ff38523a3d8fac61011108ef7ece134931cd4ba) |
| 3 top-up B (lock request above amount) | [`0x4c2485a279b8c5d113abc12eef9548b8b937cf292d5be38b32e0f92e74ef8e46`](https://testnet.bscscan.com/tx/0x4c2485a279b8c5d113abc12eef9548b8b937cf292d5be38b32e0f92e74ef8e46) |
| 3 deposit B above wallet balance | [`0xb3cf7ecb3f7cae6db5d9f355ca84a00fe252838c2edd7273578ed13a618dfc24`](https://testnet.bscscan.com/tx/0xb3cf7ecb3f7cae6db5d9f355ca84a00fe252838c2edd7273578ed13a618dfc24) |
| 4 withdraw A | [`0x308170cdf29b0f09cf55bc9bb4608c002cdd7c13a7d9ba039ebd3915cbd002e0`](https://testnet.bscscan.com/tx/0x308170cdf29b0f09cf55bc9bb4608c002cdd7c13a7d9ba039ebd3915cbd002e0) |
| 4 withdraw B | [`0xb5ab625e29a3e5791c68d88f422ec861bac8c2b0d89ab3e3bf0aca2fa45a38cc`](https://testnet.bscscan.com/tx/0xb5ab625e29a3e5791c68d88f422ec861bac8c2b0d89ab3e3bf0aca2fa45a38cc) |
| 6 finalize | [`0xb9c43fe1b3c5a714e4df71f6e709d028ff20f80965f8abbf6760d6f42487ddda`](https://testnet.bscscan.com/tx/0xb9c43fe1b3c5a714e4df71f6e709d028ff20f80965f8abbf6760d6f42487ddda) |
| 7 requestReveal | [`0xd235cb39806d6c8579915e5113ed20d6ae2236f18e849d61b43f01f500bdc95c`](https://testnet.bscscan.com/tx/0xd235cb39806d6c8579915e5113ed20d6ae2236f18e849d61b43f01f500bdc95c) |
| 9 submitReveal | [`0xedfdad7acc412bb67daf1e5c9173cf2f2850b195e26d371ce2e0883d4436076b`](https://testnet.bscscan.com/tx/0xedfdad7acc412bb67daf1e5c9173cf2f2850b195e26d371ce2e0883d4436076b) |
| 10 claim A | [`0x29f41591ca697a05cf28d8453deaeb89f96e3efae14314b1d292cb3112ed24c9`](https://testnet.bscscan.com/tx/0x29f41591ca697a05cf28d8453deaeb89f96e3efae14314b1d292cb3112ed24c9) |
| 10 claim B | [`0x3822511426f95ffa13e834564b8affac224f02a46c3b663c9d48e8a400f6294e`](https://testnet.bscscan.com/tx/0x3822511426f95ffa13e834564b8affac224f02a46c3b663c9d48e8a400f6294e) |

## v2 end-to-end run with pool recovery and reveal deadline, 2026-12-26

75 checks passed, 0 failed (`scripts/e2e.ts`). A 15-minute test season with our own wallets. The run does not exercise `recoverPool` or the reveal deadline; those are covered by local tests only. Older sections below predate these two rules.

- Season contract: [`0x1c39e250ab480aff5a0c7731863aaa84b5f8777d`](https://testnet.bscscan.com/address/0x1c39e250ab480aff5a0c7731863aaa84b5f8777d) ([source verified](https://testnet.bscscan.com/address/0x1c39e250ab480aff5a0c7731863aaa84b5f8777d#code))
- Revealed weights: flexible 557, locked 400
- Rewards from a 50 cUSDC pool, in base units (6 decimals): A 32511637, B 17488362

| Step | Transaction |
|---|---|
| 0 setOperator operator | [`0xc4c93601f5853844239a8d76bbf11459a483dc251a057654e75344545f15e402`](https://testnet.bscscan.com/tx/0xc4c93601f5853844239a8d76bbf11459a483dc251a057654e75344545f15e402) |
| 0 setOperator A | [`0x6c7da228eb557581ee8e826dc483172f5f55a2900a5f81906c1a0dde0f1432bd`](https://testnet.bscscan.com/tx/0x6c7da228eb557581ee8e826dc483172f5f55a2900a5f81906c1a0dde0f1432bd) |
| 0 setOperator B | [`0x9e417f63d415483915d52e563f8f0d50ef930b06c62e95af29d2aea8f0849f0d`](https://testnet.bscscan.com/tx/0x9e417f63d415483915d52e563f8f0d50ef930b06c62e95af29d2aea8f0849f0d) |
| 1 deploy | [`0xaedcda2f4a2ee4d771371b7e6dc27e8870c1dc483c12bc9a9aaeed81dd67d5e6`](https://testnet.bscscan.com/tx/0xaedcda2f4a2ee4d771371b7e6dc27e8870c1dc483c12bc9a9aaeed81dd67d5e6) |
| 1 setup | [`0xb83db9a767c782ebdad964799eb690271816b9081310f1023a6858b12189926e`](https://testnet.bscscan.com/tx/0xb83db9a767c782ebdad964799eb690271816b9081310f1023a6858b12189926e) |
| 2 fundPool | [`0xb0b8095e4d09326e2102d5cf39bf0896b7c7c3e049c17cedd3ebbfb928e87359`](https://testnet.bscscan.com/tx/0xb0b8095e4d09326e2102d5cf39bf0896b7c7c3e049c17cedd3ebbfb928e87359) |
| 3 deposit A | [`0x595e9a5233962f27ea2e494f77417194dc82ce0875f5d5fbaa10dbaa116cf6be`](https://testnet.bscscan.com/tx/0x595e9a5233962f27ea2e494f77417194dc82ce0875f5d5fbaa10dbaa116cf6be) |
| 3 deposit B | [`0x16aac302225d4e50d29fd108b00952a03de6eede71b3773c04f966dddc394c76`](https://testnet.bscscan.com/tx/0x16aac302225d4e50d29fd108b00952a03de6eede71b3773c04f966dddc394c76) |
| 3 top-up B (lock request above amount) | [`0xaa3f69ff3c25072864539ac4c479c3bfd63f0dd1a98b0d48613fe93e357ed734`](https://testnet.bscscan.com/tx/0xaa3f69ff3c25072864539ac4c479c3bfd63f0dd1a98b0d48613fe93e357ed734) |
| 3 deposit B above wallet balance | [`0x536a970b053bcccf25645db4f10b9c1142501e57ca1cddcf43171746cb2ee137`](https://testnet.bscscan.com/tx/0x536a970b053bcccf25645db4f10b9c1142501e57ca1cddcf43171746cb2ee137) |
| 4 refreshTier A | [`0x2bd27579d5c5107d91178a20c4bb0b600f1567a1d5de37665c91653ed1c11e21`](https://testnet.bscscan.com/tx/0x2bd27579d5c5107d91178a20c4bb0b600f1567a1d5de37665c91653ed1c11e21) |
| 4 refreshTier B | [`0x61475a1c00c7e206c34d1d08b0ab0fb567a49605b6202ad78a60e45496744a89`](https://testnet.bscscan.com/tx/0x61475a1c00c7e206c34d1d08b0ab0fb567a49605b6202ad78a60e45496744a89) |
| 5 withdraw A | [`0x47cd727726715b0fe133c8c819a515e18b12d3d9b256d0fd4c13a33d4c89dc5b`](https://testnet.bscscan.com/tx/0x47cd727726715b0fe133c8c819a515e18b12d3d9b256d0fd4c13a33d4c89dc5b) |
| 5 withdraw B | [`0x0a1a7e327bcb5a4f583912fec36b76982906250b5d62b36a9a9b021e96ec04fd`](https://testnet.bscscan.com/tx/0x0a1a7e327bcb5a4f583912fec36b76982906250b5d62b36a9a9b021e96ec04fd) |
| 6 finalize | [`0x4bd88e9dca6694150dc80b9a1f3b95dfaaca2ded0816cec3813034b95b834803`](https://testnet.bscscan.com/tx/0x4bd88e9dca6694150dc80b9a1f3b95dfaaca2ded0816cec3813034b95b834803) |
| 7 requestReveal | [`0x5fe7859ab45d0a808acccf4b6f080ec4479159524932a11c46af5a0751df1363`](https://testnet.bscscan.com/tx/0x5fe7859ab45d0a808acccf4b6f080ec4479159524932a11c46af5a0751df1363) |
| 9 submitReveal | [`0x8d5a44d36492941dd9ce4a42297a9a3026f7ea5a191a759caf15afc722ab9a62`](https://testnet.bscscan.com/tx/0x8d5a44d36492941dd9ce4a42297a9a3026f7ea5a191a759caf15afc722ab9a62) |
| 10 claim A | [`0x43123a84c6636e459f5d3c23e2ebb1f684ae22abb1f753b041135b1c6552daeb`](https://testnet.bscscan.com/tx/0x43123a84c6636e459f5d3c23e2ebb1f684ae22abb1f753b041135b1c6552daeb) |
| 10 claim B | [`0x7be0a5a08ddae68e6653acbf64d87ab17e7455d389750084d6c32d1c1478ac2b`](https://testnet.bscscan.com/tx/0x7be0a5a08ddae68e6653acbf64d87ab17e7455d389750084d6c32d1c1478ac2b) |

## v2 end-to-end run, 2026-12-26

78 checks passed, 0 failed (`scripts/e2e.ts`). A 15-minute test season with our own wallets, not a public season.

- Season contract: [`0xbed4dfe293f12d95acbcc8c6bd8d713d962455eb`](https://testnet.bscscan.com/address/0xbed4dfe293f12d95acbcc8c6bd8d713d962455eb) (source not verified on BscScan)
- Revealed weights: flexible 335, locked 1161
- Rewards from a 50 cUSDC pool, in base units (6 decimals): A 20609103, B 29390896

| Step | Transaction |
|---|---|
| 0 mint USDC B | [`0xc2ed241f10e356562dd4b93f9f195afff7dae26463292ec44f967f2338f3f789`](https://testnet.bscscan.com/tx/0xc2ed241f10e356562dd4b93f9f195afff7dae26463292ec44f967f2338f3f789) |
| 0 shield B | [`0x65008e15a0f732fd746e46fc596a3ab7fbe23cb3f741f57cc0a424c7ddcd417f`](https://testnet.bscscan.com/tx/0x65008e15a0f732fd746e46fc596a3ab7fbe23cb3f741f57cc0a424c7ddcd417f) |
| 0 setOperator operator | [`0xdf33133864112a395ff81cb1290975e4d986030d55488067d4bf56a4f6b0cc60`](https://testnet.bscscan.com/tx/0xdf33133864112a395ff81cb1290975e4d986030d55488067d4bf56a4f6b0cc60) |
| 0 setOperator A | [`0xbdafb6ecc2ffa5a81f172301f4ef22963ad57bc11bda7431e3a52fa82d49a07a`](https://testnet.bscscan.com/tx/0xbdafb6ecc2ffa5a81f172301f4ef22963ad57bc11bda7431e3a52fa82d49a07a) |
| 0 setOperator B | [`0x34d44b4681110d35b4f29305d7baeee6dd1c6af4761199d065923760ba1d5ec5`](https://testnet.bscscan.com/tx/0x34d44b4681110d35b4f29305d7baeee6dd1c6af4761199d065923760ba1d5ec5) |
| 1 deploy | [`0xa10ff2ef29bbb52961edcd6525367685ed97d1657adaad323819640e99595749`](https://testnet.bscscan.com/tx/0xa10ff2ef29bbb52961edcd6525367685ed97d1657adaad323819640e99595749) |
| 1 setup | [`0xa185d7ba72c1be40ea8347995a09835c0d7036cf4cd16d415f66a7036af64b19`](https://testnet.bscscan.com/tx/0xa185d7ba72c1be40ea8347995a09835c0d7036cf4cd16d415f66a7036af64b19) |
| 2 fundPool | [`0xbb09b6c4d488f7d53fa3e3f40c3bb62836458f284b84c2c078a8b7839e6e256b`](https://testnet.bscscan.com/tx/0xbb09b6c4d488f7d53fa3e3f40c3bb62836458f284b84c2c078a8b7839e6e256b) |
| 3 deposit A | [`0x431a9ad99546d290cf88dc30a217dd322ccbdc5d1722234dc6ee23ee1a01304a`](https://testnet.bscscan.com/tx/0x431a9ad99546d290cf88dc30a217dd322ccbdc5d1722234dc6ee23ee1a01304a) |
| 3 deposit B | [`0xb8ef80f1572999cf72bcb2abf795ef29bbd1d967fd4f9a3bdae64c9d9844decc`](https://testnet.bscscan.com/tx/0xb8ef80f1572999cf72bcb2abf795ef29bbd1d967fd4f9a3bdae64c9d9844decc) |
| 3 top-up B (lock request above amount) | [`0x4b0f9df30b82e0f6dc8e54b33477ae8519f9789bfacfddff62813bc258ba2c97`](https://testnet.bscscan.com/tx/0x4b0f9df30b82e0f6dc8e54b33477ae8519f9789bfacfddff62813bc258ba2c97) |
| 3 deposit B above wallet balance | [`0x1edc2f612c65fed82b24d1eb89f22dae24875c33fc4c80134105bcf3a6da4d09`](https://testnet.bscscan.com/tx/0x1edc2f612c65fed82b24d1eb89f22dae24875c33fc4c80134105bcf3a6da4d09) |
| 4 refreshTier A | [`0x340c250f3f5e3596a455ee7c39922d3eeae2e00fbb6f30dae8ae93b29d0afc67`](https://testnet.bscscan.com/tx/0x340c250f3f5e3596a455ee7c39922d3eeae2e00fbb6f30dae8ae93b29d0afc67) |
| 4 refreshTier B | [`0x15eae74614c39df2e7e95f979e270365f9b94ef718bba98bac399808e26b27a6`](https://testnet.bscscan.com/tx/0x15eae74614c39df2e7e95f979e270365f9b94ef718bba98bac399808e26b27a6) |
| 5 withdraw A | [`0x5538e9909844d73498cbbc4f8921715d70a7d01b9359c134b227e9df693cc8d8`](https://testnet.bscscan.com/tx/0x5538e9909844d73498cbbc4f8921715d70a7d01b9359c134b227e9df693cc8d8) |
| 5 withdraw B | [`0x5eccae8a9b20df36ff4200b0d3f4122a81d1f438df2cf9268612d33d2600e4e5`](https://testnet.bscscan.com/tx/0x5eccae8a9b20df36ff4200b0d3f4122a81d1f438df2cf9268612d33d2600e4e5) |
| 6 finalize | [`0xc0c0c8e07b7ae69afa694b5df7aa5205ee5b8b1d792d3c7258a8daee1d69c3b2`](https://testnet.bscscan.com/tx/0xc0c0c8e07b7ae69afa694b5df7aa5205ee5b8b1d792d3c7258a8daee1d69c3b2) |
| 7 requestReveal | [`0xaee9d31f2fee1862e295dc2cc07272acaffe8b8623f40db8135c56e1e50abcf8`](https://testnet.bscscan.com/tx/0xaee9d31f2fee1862e295dc2cc07272acaffe8b8623f40db8135c56e1e50abcf8) |
| 9 submitReveal | [`0x083a5c109ac52cb830898d64cf3ba6142c0c294f7d7df262b01096c90aa59fee`](https://testnet.bscscan.com/tx/0x083a5c109ac52cb830898d64cf3ba6142c0c294f7d7df262b01096c90aa59fee) |
| 10 claim A | [`0x4945402378fa4a23bec512e1c90e41b77132e8b2898693983450be70a49643a8`](https://testnet.bscscan.com/tx/0x4945402378fa4a23bec512e1c90e41b77132e8b2898693983450be70a49643a8) |
| 10 claim B | [`0x9fbfac1fee04a8cd9e02e2a00e876178f5d4fa203efec14e982223842f66f679`](https://testnet.bscscan.com/tx/0x9fbfac1fee04a8cd9e02e2a00e876178f5d4fa203efec14e982223842f66f679) |

## v2 browser test season, 2026-12-26

For testing the v2 web app with our own wallets. 09:11:31 to 10:11:31 UTC (`scripts/deploy.ts`, test preset).

- Season contract: [`0x21a2197BCAc50ef1aB66CaBc063621548313AD0f`](https://testnet.bscscan.com/address/0x21a2197BCAc50ef1aB66CaBc063621548313AD0f) ([source verified](https://testnet.bscscan.com/address/0x21a2197BCAc50ef1aB66CaBc063621548313AD0f#code))
- Deploy: [`0xbff7c5c141d1007c8eb399b7c9317fdd9fb1d008f6b29c46ab559f2fef97685c`](https://testnet.bscscan.com/tx/0xbff7c5c141d1007c8eb399b7c9317fdd9fb1d008f6b29c46ab559f2fef97685c)
- Fund pool: [`0x6ef2f8fa45753318c6418af0f34d96db131f6015a5565f970a57544fa968dcf1`](https://testnet.bscscan.com/tx/0x6ef2f8fa45753318c6418af0f34d96db131f6015a5565f970a57544fa968dcf1)

Result: one participant, the operator's own wallet, using the app run locally. Deposit, claim and reward decrypt (50 cUSDC, the whole pool) worked, and "Verify my reward" matched the recomputed value. Settled with `scripts/keeper.ts`:

- finalize: [`0x3efb281413a825ffe9daf44273930cc81cc43969dc9ec9443208fbe3f10e8671`](https://testnet.bscscan.com/tx/0x3efb281413a825ffe9daf44273930cc81cc43969dc9ec9443208fbe3f10e8671)
- requestReveal: [`0xe22bc80acf9602793c3ea6a52bc196716e47d708741e9af998ff7d3a00c4e922`](https://testnet.bscscan.com/tx/0xe22bc80acf9602793c3ea6a52bc196716e47d708741e9af998ff7d3a00c4e922)
- submitReveal: [`0xf6e0fbe8cce022242d58a96e88ccd26730df08430f2c756eadca7b56cf4338e9`](https://testnet.bscscan.com/tx/0xf6e0fbe8cce022242d58a96e88ccd26730df08430f2c756eadca7b56cf4338e9)

## v1 records

**Everything below is v1.** The contract at these addresses is not the file now in `contracts/`: the v1 source of the first season is verified on BscScan. The scripts named below have since been changed for v2. In v1 the sealed weights did not change payouts, which is why v2 exists.

### End-to-end run, 2026-12-25

53 checks passed, 0 failed (`scripts/e2e.ts`). A short test season with our own wallets, not a public season. The revealed weights did not affect the rewards: they follow capped balance-time.

- Season contract: [`0x6f475f519f5b88e73845275362ca7b0101507f5a`](https://testnet.bscscan.com/address/0x6f475f519f5b88e73845275362ca7b0101507f5a) ([source verified](https://testnet.bscscan.com/address/0x6f475f519f5b88e73845275362ca7b0101507f5a#code))
- Token (cUSDC mock): `0xbD875FBC6048461f703691793049Da082CeF9e78`
- Deposits: A 300 cUSDC, B 100 cUSDC. Pool: 50 cUSDC.
- Revealed weights: 156, 15, 33 (each in [1, 257))
- Rewards in base units (6 decimals): A 37537537, B 12462462
- Refused decrypts checked: stranger (tier, points), operator (a weight), user (own points)

| Step | Transaction |
|---|---|
| 0 mint USDC operator | [`0xdb1231c520d620b8b2e4cbd97805aa7c54cad3b3492b551f5d723b8f219b73ba`](https://testnet.bscscan.com/tx/0xdb1231c520d620b8b2e4cbd97805aa7c54cad3b3492b551f5d723b8f219b73ba) |
| 0 shield operator | [`0x869018e352e6a9998664569822b3c8e2567663748fd502b8c891d3c87d92e450`](https://testnet.bscscan.com/tx/0x869018e352e6a9998664569822b3c8e2567663748fd502b8c891d3c87d92e450) |
| 0 mint USDC A | [`0x10acb5abe27a08258636832c3e357de8ba87be5a49b51be431ba5076b82e637a`](https://testnet.bscscan.com/tx/0x10acb5abe27a08258636832c3e357de8ba87be5a49b51be431ba5076b82e637a) |
| 0 shield A | [`0xddef978db29326d41707c8d3e33da416dd7691414e8f9cb0849e53ef9cd9670e`](https://testnet.bscscan.com/tx/0xddef978db29326d41707c8d3e33da416dd7691414e8f9cb0849e53ef9cd9670e) |
| 0 mint USDC B | [`0x4ddf63f1bcbf18daed797b93d877ed8d87167ea52dde8ead7a263f5ac49aff2f`](https://testnet.bscscan.com/tx/0x4ddf63f1bcbf18daed797b93d877ed8d87167ea52dde8ead7a263f5ac49aff2f) |
| 0 shield B | [`0x391781521f94f2337dff93d67cf3772574556ad8c6d9011ec4cc972f1b777d56`](https://testnet.bscscan.com/tx/0x391781521f94f2337dff93d67cf3772574556ad8c6d9011ec4cc972f1b777d56) |
| 0 setOperator operator | [`0x45934d45f3bb4999dc16332f96a4614b7cc2f8b4d1df5d395ffef7eca022c687`](https://testnet.bscscan.com/tx/0x45934d45f3bb4999dc16332f96a4614b7cc2f8b4d1df5d395ffef7eca022c687) |
| 0 setOperator A | [`0x7b9d1d180f366e6b7df5a068cd16abc701ddb355d2b4d6be2e11cec76e6646ca`](https://testnet.bscscan.com/tx/0x7b9d1d180f366e6b7df5a068cd16abc701ddb355d2b4d6be2e11cec76e6646ca) |
| 0 setOperator B | [`0x702e3cf7d5cfa3075bb5f307eee8848b433a1c38220356bac6d2811dfc6a0fdd`](https://testnet.bscscan.com/tx/0x702e3cf7d5cfa3075bb5f307eee8848b433a1c38220356bac6d2811dfc6a0fdd) |
| 1 deploy | [`0x57ffd4982efca6265e27c73fd5cbbfcbf6e850e7e6ddc3b4ca0927866672c52b`](https://testnet.bscscan.com/tx/0x57ffd4982efca6265e27c73fd5cbbfcbf6e850e7e6ddc3b4ca0927866672c52b) |
| 1 setup | [`0x5d3911131c188d347469ae682b63251ee6b0d2561698e2a58272941f44e2a206`](https://testnet.bscscan.com/tx/0x5d3911131c188d347469ae682b63251ee6b0d2561698e2a58272941f44e2a206) |
| 2 fundPool | [`0xd983b3acb00ac5588fb9f9af8e37363249edddfbb3526e7bd2b5031e993da3d4`](https://testnet.bscscan.com/tx/0xd983b3acb00ac5588fb9f9af8e37363249edddfbb3526e7bd2b5031e993da3d4) |
| 3 deposit A | [`0x2ce1c81723c5a7b8294148b4ce549be73b2384a052676792ee43644c1af90541`](https://testnet.bscscan.com/tx/0x2ce1c81723c5a7b8294148b4ce549be73b2384a052676792ee43644c1af90541) |
| 3 deposit B | [`0x5301124f224626b1602c3a7c744d2d11f86f1fde49871666eb1402ed03fd0cc9`](https://testnet.bscscan.com/tx/0x5301124f224626b1602c3a7c744d2d11f86f1fde49871666eb1402ed03fd0cc9) |
| 4 refreshTier A | [`0x5d66c0a37d042c8e05551a213114701daafe5937922f12144e575518a79a69e7`](https://testnet.bscscan.com/tx/0x5d66c0a37d042c8e05551a213114701daafe5937922f12144e575518a79a69e7) |
| 6 finalize | [`0x8b6b47662a71d349cd929b445d55043b0ce0c13c05b06050e59848912fd24b76`](https://testnet.bscscan.com/tx/0x8b6b47662a71d349cd929b445d55043b0ce0c13c05b06050e59848912fd24b76) |
| 7 requestReveal | [`0x80bf626519286481b03686954f995e46d126b1dae76bef4b5f9b01ea511111de`](https://testnet.bscscan.com/tx/0x80bf626519286481b03686954f995e46d126b1dae76bef4b5f9b01ea511111de) |
| 9 submitReveal | [`0xf532c88f72b00687d467d4ed5171812a8f0710be4352cc3accd4ed54c3b28e5a`](https://testnet.bscscan.com/tx/0xf532c88f72b00687d467d4ed5171812a8f0710be4352cc3accd4ed54c3b28e5a) |
| 10 claim A | [`0xf5fa1359176836da4438bba142c48b5de139badeb2084ca2d7bfffc1f0270159`](https://testnet.bscscan.com/tx/0xf5fa1359176836da4438bba142c48b5de139badeb2084ca2d7bfffc1f0270159) |
| 10 claim B | [`0x96b9f5dccc7a5fee7671dfdb279027712b2b4e32b019dde2a78ee71b9bef10ce`](https://testnet.bscscan.com/tx/0x96b9f5dccc7a5fee7671dfdb279027712b2b4e32b019dde2a78ee71b9bef10ce) |

### Browser test season, 2026-12-25

For testing the web app with our own wallets. 17:23:50 to 18:23:50 UTC, 10-minute epochs, pool 50 cUSDC (`scripts/deploy.ts`).

- Season contract: [`0x7990e3A36d8a2B73Df4DF0dB99675710b9BA79B0`](https://testnet.bscscan.com/address/0x7990e3A36d8a2B73Df4DF0dB99675710b9BA79B0)
- Deploy: [`0x586597bd8a8e4bbb776fe0335a7ff625fc82faf3fb1b32aa96003cb9aaa382c6`](https://testnet.bscscan.com/tx/0x586597bd8a8e4bbb776fe0335a7ff625fc82faf3fb1b32aa96003cb9aaa382c6)
- Fund pool: [`0x88ebc351fad1e8fcc143fd47851eba945938a7c1cf4362a6f1f57cfc9fe983d4`](https://testnet.bscscan.com/tx/0x88ebc351fad1e8fcc143fd47851eba945938a7c1cf4362a6f1f57cfc9fe983d4)

Result: one participant, the operator's own wallet, using the hosted app. Deposit, withdraw, balance and tier decrypts, claim and reward decrypt (50 cUSDC, the whole pool) all worked, and "Verify my reward" matched the recomputed value. With one participant this says nothing about privacy after the reveal. Settled with `scripts/keeper.ts`:

- finalize: [`0x9d67370b2c0204e5678d444faa517c04c2d52c71b7dc7ec1fdf48b8712f7162b`](https://testnet.bscscan.com/tx/0x9d67370b2c0204e5678d444faa517c04c2d52c71b7dc7ec1fdf48b8712f7162b)
- requestReveal: [`0xcb8a234255e123d7599da43f08971e9ae62e2bc96bdc5c7e0b5206487c6c92f1`](https://testnet.bscscan.com/tx/0xcb8a234255e123d7599da43f08971e9ae62e2bc96bdc5c7e0b5206487c6c92f1)
- submitReveal: [`0x7afb910dcb32fc5ccdcdcbd9a63b1d75f980c7a70470044e280eb313c999cb0c`](https://testnet.bscscan.com/tx/0x7afb910dcb32fc5ccdcdcbd9a63b1d75f980c7a70470044e280eb313c999cb0c)
