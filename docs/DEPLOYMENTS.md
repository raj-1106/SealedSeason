# Deployments (BSC testnet, chain 97)

## End-to-end run, 2026-12-25

53 checks passed, 0 failed (`scripts/e2e.ts`). A short test season with our own wallets, not a public season. The revealed weights did not affect the rewards: they follow capped balance-time (see the known flaw in the README).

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

## Browser test season, 2026-12-25

For testing the web app with our own wallets. 17:23:50 to 18:23:50 UTC, 10-minute epochs, pool 50 cUSDC (`scripts/deploy.ts`).

- Season contract: [`0x7990e3A36d8a2B73Df4DF0dB99675710b9BA79B0`](https://testnet.bscscan.com/address/0x7990e3A36d8a2B73Df4DF0dB99675710b9BA79B0)
- Deploy: [`0x586597bd8a8e4bbb776fe0335a7ff625fc82faf3fb1b32aa96003cb9aaa382c6`](https://testnet.bscscan.com/tx/0x586597bd8a8e4bbb776fe0335a7ff625fc82faf3fb1b32aa96003cb9aaa382c6)
- Fund pool: [`0x88ebc351fad1e8fcc143fd47851eba945938a7c1cf4362a6f1f57cfc9fe983d4`](https://testnet.bscscan.com/tx/0x88ebc351fad1e8fcc143fd47851eba945938a7c1cf4362a6f1f57cfc9fe983d4)

Result: one participant, the operator's own wallet, using the hosted app. Deposit, withdraw, balance and tier decrypts, claim and reward decrypt (50 cUSDC, the whole pool) all worked, and "Verify my reward" matched the recomputed value. With one participant this says nothing about privacy after the reveal. Settled with `scripts/keeper.ts`:

- finalize: [`0x9d67370b2c0204e5678d444faa517c04c2d52c71b7dc7ec1fdf48b8712f7162b`](https://testnet.bscscan.com/tx/0x9d67370b2c0204e5678d444faa517c04c2d52c71b7dc7ec1fdf48b8712f7162b)
- requestReveal: [`0xcb8a234255e123d7599da43f08971e9ae62e2bc96bdc5c7e0b5206487c6c92f1`](https://testnet.bscscan.com/tx/0xcb8a234255e123d7599da43f08971e9ae62e2bc96bdc5c7e0b5206487c6c92f1)
- submitReveal: [`0x7afb910dcb32fc5ccdcdcbd9a63b1d75f980c7a70470044e280eb313c999cb0c`](https://testnet.bscscan.com/tx/0x7afb910dcb32fc5ccdcdcbd9a63b1d75f980c7a70470044e280eb313c999cb0c)
