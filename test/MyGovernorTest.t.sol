//SPDX-License-Identifier: MIT

pragma solidity ^0.8.24;
import {Test, console} from "forge-std/Test.sol";
import {MyGovernor} from "../src/MyGovernor.sol";
import {GovToken} from "../src/GovToken.sol";
import {TimeLock} from "../src/TimeLock.sol";
import {Box} from "../src/Box.sol";

contract MyGovernorTest is Test {
    MyGovernor governor;
    GovToken govToken;
    TimeLock timeLock;
    Box box;

    address public USER = makeAddr("USER");
    address public constant VOTER = address(1);
    address[] proposers;
    address[] executors;
    address[] addressesToCall;

    bytes[] functionCalls;

    uint256 public constant INITIAL_SUPPLY = 100 ether;
    uint256 public constant MIN_DELAY = 3600;
    uint256 public constant QUORUM_PERCENTAGE = 4;
    uint256 public constant VOTING_PERIOD = 50400;
    uint256 public constant VOTING_DELAY = 1;
    uint256[] values;

    function setUp() public {
        govToken = new GovToken();
        govToken.mint(USER, INITIAL_SUPPLY);

        vm.startPrank(USER);
        govToken.delegate(USER);

        timeLock = new TimeLock(MIN_DELAY, proposers, executors);
        governor = new MyGovernor(govToken, timeLock);

        bytes32 PROPOSER_ROLE = timeLock.PROPOSER_ROLE();
        bytes32 EXECUTOR_ROLE = timeLock.EXECUTOR_ROLE();
        bytes32 DEFAULT_ADMIN_ROLE = timeLock.DEFAULT_ADMIN_ROLE();

        timeLock.grantRole(PROPOSER_ROLE, address(governor));
        timeLock.grantRole(EXECUTOR_ROLE, address(0));
        timeLock.revokeRole(DEFAULT_ADMIN_ROLE, USER);

        box = new Box();
        box.transferOwnership(address(timeLock));
        vm.stopPrank();
    }

    function testCannotUpdateBoxWithoutGovernance() public {
        vm.expectRevert("Ownable: caller is not the owner");
        box.store(42);
    }

    function testGovernanceUpdatesBox() public {
        uint256 valueToStore = 7426;
        string memory description = "Store a new value in Box";
        bytes memory encodedFunctionCall = abi.encodeWithSignature("store(uint256)", valueToStore);

        addressesToCall.push(address(box));
        values.push(0);
        functionCalls.push(encodedFunctionCall);

        // Propose to the DAO
        uint256 proposalId = governor.propose(addressesToCall, values, functionCalls, description);

        console.log("Proposal State:", uint256(governor.state(proposalId))); //Pending, 0
        assertEq(uint256(governor.state(proposalId)), 0);

        vm.warp(block.timestamp + VOTING_DELAY + 1);
        vm.roll(block.number + VOTING_DELAY + 1);

        console.log("Proposal State:", uint256(governor.state(proposalId))); //Active, 1
        assertEq(uint256(governor.state(proposalId)), 1);

        // Vote
        string memory reason = "I want to learn how to vote in a DAO";
        // 0 = Against, 1 = For, 2 = Abstain for this example
        uint8 voteWay = 1;
        vm.prank(USER);
        governor.castVoteWithReason(proposalId, voteWay, reason);

        (uint256 againstVotes, uint256 forVotes, uint256 abstainVotes) = governor.proposalVotes(proposalId);
        console.log("Against:", againstVotes);
        console.log("For:", forVotes);
        console.log("Abstain:", abstainVotes);

        vm.warp(block.timestamp + VOTING_PERIOD + 1);
        vm.roll(block.number + VOTING_PERIOD + 1);

        console.log("Proposal State:", uint256(governor.state(proposalId))); //Succeeded, 4
        assertEq(uint256(governor.state(proposalId)), 4);

        // Queue
        bytes32 descriptionHash = keccak256(abi.encodePacked(description));
        governor.queue(addressesToCall, values, functionCalls, descriptionHash);
        vm.roll(block.number + MIN_DELAY + 1);
        vm.warp(block.timestamp + MIN_DELAY + 1);
        console.log("Proposal State:", uint256(governor.state(proposalId))); //Queued, 5
        assertEq(uint256(governor.state(proposalId)), 5);

        // Execute
        governor.execute(addressesToCall, values, functionCalls, descriptionHash);
        console.log("Proposal State:", uint256(governor.state(proposalId))); //Executed, 7
        assertEq(uint256(governor.state(proposalId)), 7);
        assertEq(box.getNumber(), valueToStore);
    }
}
