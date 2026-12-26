// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {FHE, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @dev Not a token: only what fundPool calls, and it reports one base unit less than asked.
contract ShortToken is ZamaBscConfig {
    function confidentialTransferFrom(address, address, euint64 amount) external returns (euint64 moved) {
        moved = FHE.sub(amount, 1);
        FHE.allowTransient(moved, msg.sender);
    }
}
