// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {IMulticall3} from "forge-std/interfaces/IMulticall3.sol";
import {Glade} from "../src/Glade.sol";
import {IGlade} from "../src/IGlade.sol";

contract Bumper {
    uint256 public count;
    function bump() external payable {
        count += 1;
    }
}

contract EthSender {
    function sendVia(address payable to) external payable {
        to.transfer(msg.value);
    }
}

contract Reverter {
    function boom() external payable {
        revert("boom");
    }
}

contract Glade7702Test is Test {
    Glade impl;
    Bumper bumper;
    EthSender sender;
    Reverter reverter;

    uint256 internal eoaPk = 0xA11CE;
    address payable internal eoa;

    address internal stranger = makeAddr("stranger");

    function setUp() public {
        eoa = payable(vm.addr(eoaPk));

        impl = new Glade();
        bumper = new Bumper();
        sender = new EthSender();
        reverter = new Reverter();

        vm.signAndAttachDelegation(address(impl), eoaPk);

        vm.deal(eoa, 10 ether);
        vm.deal(stranger, 10 ether);
        vm.deal(address(sender), 10 ether);
    }

    function test_freshDelegation_delayIsZero() public view {
        assertEq(Glade(eoa).delay(), 0);
    }

    function test_freshDelegation_ownerIsEoa() public view {
        assertEq(Glade(eoa).owner(), eoa);
    }

    function test_eoa_setsDelayViaSelfCall() public {
        vm.expectEmit(true, true, true, true, eoa);
        emit IGlade.DelayUpdated(0, 1 days);

        vm.prank(eoa);
        Glade(eoa).setDelay(1 days);

        assertEq(Glade(eoa).delay(), 1 days);
    }

    function test_setDelay_revertsForThirdParty() public {
        vm.prank(stranger);
        vm.expectRevert(IGlade.Unauthorized.selector);
        Glade(eoa).setDelay(1 days);
    }

    function test_setDelay_zeroReverts() public {
        vm.prank(eoa);
        vm.expectRevert(IGlade.MinDelayNull.selector);
        Glade(eoa).setDelay(0);
    }

    function test_queue_revertsBeforeDelaySet() public {
        IMulticall3.Call3Value[] memory calls = _bumpCalls();

        vm.prank(eoa);
        vm.expectRevert(IGlade.MinDelayNull.selector);
        Glade(eoa).queue(calls, bytes32(uint256(1)));
    }

    function test_queue_revertsOnEmptyCalls() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = new IMulticall3.Call3Value[](0);

        vm.expectRevert(IGlade.EmptyCalls.selector);
        Glade(eoa).queue(calls, bytes32(uint256(1)));
        vm.stopPrank();
    }

    function test_queue_revertsOnDuplicateId() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = _bumpCalls();
        bytes32 salt = bytes32(uint256(1));
        bytes32 id = Glade(eoa).hashOperation(calls, salt);

        Glade(eoa).queue(calls, salt);

        vm.expectRevert(abi.encodeWithSelector(IGlade.ActionAlreadyQueued.selector, id));
        Glade(eoa).queue(calls, salt);
        vm.stopPrank();
    }

    function test_queueThenExec_happyPath() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = _bumpCalls();
        bytes32 salt = bytes32(uint256(1));
        bytes32 id = Glade(eoa).hashOperation(calls, salt);

        Glade(eoa).queue(calls, salt);
        assertEq(Glade(eoa).queuedActions(id), block.timestamp + 1 days);

        vm.warp(block.timestamp + 1 days);

        vm.expectEmit(true, true, false, true, eoa);
        emit IGlade.CallExecuted(id, 0, address(bumper), 0, abi.encodeCall(Bumper.bump, ()));

        Glade(eoa).exec(calls, salt);
        vm.stopPrank();

        assertEq(bumper.count(), 1);
        assertEq(Glade(eoa).queuedActions(id), 0);
    }

    function test_exec_neverQueuedReverts() public {
        vm.prank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = _bumpCalls();
        bytes32 salt = bytes32(uint256(0xdeadbeef));
        bytes32 id = Glade(eoa).hashOperation(calls, salt);

        vm.prank(eoa);
        vm.expectRevert(abi.encodeWithSelector(IGlade.ActionNotAllowed.selector, id));
        Glade(eoa).exec(calls, salt);
    }

    function test_exec_revertsBeforeReady() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = _bumpCalls();
        bytes32 salt = bytes32(uint256(3));
        bytes32 id = Glade(eoa).hashOperation(calls, salt);

        Glade(eoa).queue(calls, salt);

        vm.warp(block.timestamp + 1 days - 1);

        vm.expectRevert(abi.encodeWithSelector(IGlade.ActionNotAllowed.selector, id));
        Glade(eoa).exec(calls, salt);
        vm.stopPrank();
    }

    function test_exec_revertsAfterExpiry() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = _bumpCalls();
        bytes32 salt = bytes32(uint256(4));
        bytes32 id = Glade(eoa).hashOperation(calls, salt);

        Glade(eoa).queue(calls, salt);

        // ready = block.timestamp + 1 days; expiry = ready + 30 days. Warp past it.
        vm.warp(block.timestamp + 1 days + Glade(eoa).EXPIRY_WINDOW() + 1);

        vm.expectRevert(abi.encodeWithSelector(IGlade.ActionNotAllowed.selector, id));
        Glade(eoa).exec(calls, salt);
        vm.stopPrank();
    }

    function test_exec_succeedsAtExpiryBoundary() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = _bumpCalls();
        bytes32 salt = bytes32(uint256(5));

        Glade(eoa).queue(calls, salt);

        // exec exactly at ready + EXPIRY_WINDOW must still succeed (boundary inclusive).
        vm.warp(block.timestamp + 1 days + Glade(eoa).EXPIRY_WINDOW());

        Glade(eoa).exec(calls, salt);
        vm.stopPrank();

        assertEq(bumper.count(), 1);
    }

    function test_exec_revertsWhenCallFails() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        bytes memory data = abi.encodeCall(Reverter.boom, ());
        IMulticall3.Call3Value[] memory calls = new IMulticall3.Call3Value[](1);
        calls[0] = IMulticall3.Call3Value({
            target: address(reverter),
            allowFailure: false,
            value: 0,
            callData: data
        });
        bytes32 salt = bytes32(uint256(0xbad));

        Glade(eoa).queue(calls, salt);
        vm.warp(block.timestamp + 1 days);

        vm.expectRevert(
            abi.encodeWithSelector(
                IGlade.ExecutionFailed.selector,
                address(reverter),
                uint256(0),
                data
            )
        );
        Glade(eoa).exec(calls, salt);
        vm.stopPrank();
    }

    function test_exec_doubleExecReverts() public {
        vm.startPrank(eoa);
        Glade(eoa).setDelay(1 days);

        IMulticall3.Call3Value[] memory calls = _bumpCalls();
        bytes32 salt = bytes32(uint256(2));
        bytes32 id = Glade(eoa).hashOperation(calls, salt);

        Glade(eoa).queue(calls, salt);
        vm.warp(block.timestamp + 1 days);
        Glade(eoa).exec(calls, salt);

        vm.expectRevert(abi.encodeWithSelector(IGlade.ActionNotAllowed.selector, id));
        Glade(eoa).exec(calls, salt);
        vm.stopPrank();
    }

    function test_delegatedEOA_canReceiveEth() public {
        uint256 before = eoa.balance;
        sender.sendVia{value: 1 ether}(eoa);
        assertEq(eoa.balance, before + 1 ether);
    }

    function test_implCannotBeCalledByRandom() public {
        IMulticall3.Call3Value[] memory calls = _bumpCalls();

        vm.prank(stranger);
        vm.expectRevert(IGlade.Unauthorized.selector);
        impl.queue(calls, bytes32(uint256(1)));
    }

    function _bumpCalls() internal view returns (IMulticall3.Call3Value[] memory calls) {
        calls = new IMulticall3.Call3Value[](1);
        calls[0] = IMulticall3.Call3Value({
            target: address(bumper),
            allowFailure: false,
            value: 0,
            callData: abi.encodeCall(Bumper.bump, ())
        });
    }
}
