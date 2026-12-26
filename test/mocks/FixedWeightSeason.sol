// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {SealedSeason} from "../../contracts/SealedSeason.sol";

/// @dev Test only: weights come from the constructor instead of randEuint64.
contract FixedWeightSeason is SealedSeason {
    uint64[2] private _fixed;

    constructor(
        address token_,
        uint64 start_,
        uint64 end_,
        uint64 epochLen_,
        uint64 pool_,
        uint64[2] memory fixed_,
        uint64 maxAcc_,
        uint32 maxParticipants_
    ) SealedSeason(token_, start_, end_, epochLen_, pool_, maxAcc_, maxParticipants_) {
        _fixed = fixed_;
    }

    function _drawWeights() internal override returns (euint64[2] memory w) {
        for (uint256 i; i < 2; ++i) {
            w[i] = FHE.asEuint64(_fixed[i]);
        }
    }
}
