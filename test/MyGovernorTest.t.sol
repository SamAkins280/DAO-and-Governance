//SPDX-License-Identifier: MIT
pragma solidity ^0.8.18;

import {Test, console} from "forge-std/Test.sol";
import {MyGovernor} from "../src/MyGovernor.sol";
import {Box} from "../src/Box.sol";
import {TimeLock} from "../src/TimeLock.sol";
import {GovToken} from "../src/GovToken.sol";

contract MyGovernorTest is Test {
    MyGovernor governor;
    Box box;
    TimeLock timeLock;
    GovToken govToken;

    address public USER = makeAddr("user");
    uint256 public constant INITIAL_SUPPLY = 100 ether;

    address[] proposers;
    address[] executors;

    uint256[] values;
    bytes[] calldatas;
    address[] targets;

    uint256 public constant MIN_DELAY = 3600; // 1 HOUR
    uint256 public constant VOTING_DELAY = 1; // How many blocks till a vote is active
    uint256 public constant VOTING_PERIOD = 50400; // 1 WEEK

    function setUp() public {
        govToken = new GovToken();
        govToken.mint(USER, INITIAL_SUPPLY);

        vm.startPrank(USER);
        govToken.delegate(USER);
        timeLock = new TimeLock(MIN_DELAY, proposers, executors);

        governor = new MyGovernor(govToken, timeLock);

        // Creating Roles
        bytes32 proposalRole = timeLock.PROPOSER_ROLE(); // Only the governor can propose to the timeLock
        bytes32 executorRole = timeLock.EXECUTOR_ROLE();
        bytes32 adminRole = timeLock.DEFAULT_ADMIN_ROLE();

        timeLock.grantRole(proposalRole, address(governor));
        timeLock.grantRole(executorRole, address(0));
        timeLock.revokeRole(adminRole, USER);
        vm.stopPrank();

        box = new Box();
        box.transferOwnership(address(timeLock));
    }

    function testCantUpdateBoxWithoutGovernance() public {
        vm.expectRevert();
        box.store(1);
    }

    function testGovernanceCanUpdatesBox() public {
        uint256 valueToStore = 888;
        string memory description = "store 1 in Box";
        bytes memory encodedFunctionCall = abi.encodeWithSignature("store(uint256)", valueToStore);
        values.push(0);
        calldatas.push(encodedFunctionCall);
        targets.push(address(box));

        uint256 votingDelay = governor.votingDelay();
        uint256 votingPeriod = governor.votingPeriod();

        // 1. propose to the DAO
        uint256 proposalId = governor.propose(targets, values, calldatas, description);

        // view the state of the proposal
        console.log("Proposal State: ", uint256(governor.state(proposalId))); // The state should `pending` as "0"

        // warp timeLock
        // vm.warp(block.timestamp + VOTING_DELAY + 1);
        // vm.roll(block.number + VOTING_DELAY + 1);
        // console.log("Governor clock mode:", governor.CLOCK_MODE());

        vm.roll(block.number + votingDelay + 1);

        console.log("Proposal State: ", uint256(governor.state(proposalId))); // This should `active` as "1"

        // 2. Vote :Since enough time has passed, we can now "VOTE"
        string memory reason = "cuz i fucking own the it, lol";

        uint8 voteWay = 1; // voting yes
        vm.prank(USER);
        governor.castVoteWithReason(proposalId, voteWay, reason);

        // vm.warp(block.timestamp + VOTING_PERIOD + 1);

        vm.roll(block.number + votingPeriod + 1);

        // 3. Queue the tx
        bytes32 descriptionHash = keccak256(abi.encodePacked(description));
        governor.queue(targets, values, calldatas, descriptionHash);

        // vm.warp(block.timestamp + MIN_DELAY + 1);

        vm.warp(block.timestamp + MIN_DELAY + 1);
        vm.roll(block.number + 1);

        // 4. Execute
        governor.execute(targets, values, calldatas, descriptionHash);

        console.log("Box value: ", box.getNumber());
        assert(box.getNumber() == valueToStore);
    }
}
