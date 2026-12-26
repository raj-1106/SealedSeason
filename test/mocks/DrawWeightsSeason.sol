// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {SealedSeason} from "../../contracts/SealedSeason.sol";

/// @dev Test only: exposes the real _drawWeights and makes each draw publicly decryptable.
contract DrawWeightsSeason is SealedSeason {
    constructor(
        address token_,
        uint64 start_,
        uint64 end_,
        uint64 epochLen_,
        uint64 pool_,
        uint64 maxAcc_,
        uint32 maxParticipants_
    ) SealedSeason(token_, start_, end_, epochLen_, pool_, maxAcc_, maxParticipants_) {}

    function draw() external returns (euint64 wF, euint64 wL) {
        euint64[2] memory w = _drawWeights();
        for (uint256 i; i < 2; ++i) {
            FHE.makePubliclyDecryptable(w[i]);
        }
        return (w[0], w[1]);
    }
}
