pragma solidity ^0.8.26;

import {IMulticall3} from "forge-std/interfaces/IMulticall3.sol";

import {IGlade} from "./IGlade.sol";

/// @title Glade
/// @notice EIP-7702 timelock module: queues batched calls and executes them after a
///         configurable delay. Designed to be the delegated implementation for an EOA
///         via EIP-7702. The EOA's first self-call after delegation must be
///         `setDelay(N)` to initialize the timelock; `queue` reverts until then.
/// @dev Authorization is structurally tied to `address(this)`, not a stored owner, so
///      a single deployed implementation can serve any number of delegating EOAs
///      without per-EOA initialization of an ownership slot.
contract Glade is IGlade {

    /// @notice Enforced time delay applied to each newly-queued operation, in seconds.
    /// @dev Initialized to zero for every delegating EOA. Must be set via `setDelay`
    ///      before any `queue` call will succeed.
    uint256 public delay;

    /// @notice Timestamp at which a queued operation becomes executable, keyed by
    ///         operation id. Zero means the operation is not queued (or has already executed).
    mapping (bytes32 proposalHash => uint256 executionTime) public queuedActions;

    /// @notice Time window after `executionTime` during which an operation remains
    ///         executable. Past this window, `exec` reverts with `ActionNotAllowed`.
    /// @dev Bounds the lifetime of stale queued ops — protects against re-delegation
    ///      footguns and gas-griefed targets that would otherwise pin an op forever.
    uint256 public constant EXPIRY_WINDOW = 30 days;

    /// @dev Restricts a function to self-calls only. In 7702 the delegating EOA's
    ///      address is `address(this)` at runtime, so this modifier admits the EOA
    ///      itself (and only the EOA). Direct calls to the implementation contract
    ///      are also blocked because no external caller can be the impl's address.
    modifier onlyOwner() {
        require(msg.sender == address(this), Unauthorized());
        _;
    }

    /// @notice Returns the address that controls this Glade.
    /// @return The contract's own address. For a 7702-delegated EOA this is the EOA
    ///         itself; for the implementation contract called directly, it is the
    ///         implementation's address.
    function owner() external view returns (address) {
        return address(this);
    }

    /// @notice Internal helper that updates `delay` and emits `DelayUpdated`.
    /// @dev Reverts with `MinDelayNull` if `_delay` is zero.
    /// @param _delay the new delay in seconds; must be non-zero
    function _setDelay(uint256 _delay) private {
        require(_delay != 0, MinDelayNull());

        emit DelayUpdated(delay, _delay);
        delay = _delay;
    }

    /// @notice Computes the deterministic id of an operation (a batch of calls).
    /// @dev The id is `keccak256(abi.encode(calls, salt))`. Used as the key in
    ///      `queuedActions` and as the indexed `id` field on emitted events.
    /// @param calls the batch of calls forming the operation
    /// @param salt arbitrary value to disambiguate otherwise-identical batches
    /// @return the keccak256 hash that identifies the operation
    function hashOperation(
        IMulticall3.Call3Value[] calldata calls,
        bytes32 salt
    ) public pure returns (bytes32) {
        return keccak256(abi.encode(calls, salt));
    }

    /// @notice Updates the time delay applied to subsequent `queue` calls. The first
    ///         call after a fresh 7702 delegation also serves as initialization,
    ///         taking the storage slot from 0 to a usable value.
    /// @dev Restricted to self-calls. Reverts with `MinDelayNull` if `_delay` is zero.
    /// @param _delay the new delay in seconds; must be non-zero
    function setDelay(uint256 _delay) external onlyOwner {
        _setDelay(_delay);
    }

    /// @notice Schedules a batch of calls for execution after `delay` seconds.
    /// @dev Restricted to self-calls. Reverts if no delay has been set, the batch is
    ///      empty, or the same id is already queued. Emits `CallScheduled` for each
    ///      call in the batch.
    /// @param calls the batch of calls to queue
    /// @param salt arbitrary value to disambiguate otherwise-identical batches
    function queue(IMulticall3.Call3Value[] calldata calls, bytes32 salt) external onlyOwner {
        /// Checks
        require(delay != 0, MinDelayNull());
        require(calls.length != 0, EmptyCalls());
        bytes32 id = hashOperation(calls, salt);
        require(queuedActions[id] == 0, ActionAlreadyQueued(id));

        for (uint256 i = 0; i < calls.length; i++) {
            emit CallScheduled(
                id,
                i,
                calls[i].target,
                calls[i].value,
                calls[i].callData,
                salt,
                delay
            );
        }

        /// Effects
        queuedActions[id] = block.timestamp + delay;

        /// No Interactions
    }

    /// @notice Executes a previously queued batch once its delay has elapsed.
    /// @dev Restricted to self-calls. Reverts with `ActionNotAllowed` if the operation
    ///      was never queued (`ready == 0`), is not yet ready, or has already been
    ///      executed. Clears the queue entry before issuing the external calls
    ///      (checks-effects-interactions). Reverts with `ExecutionFailed` if any
    ///      underlying call fails. Emits `CallExecuted` for each call in the batch.
    /// @param calls the batch of calls to execute (must match the queued batch)
    /// @param salt the salt the batch was queued with
    function exec(IMulticall3.Call3Value[] calldata calls, bytes32 salt) external onlyOwner {
        bytes32 id = hashOperation(calls, salt);

        /// Checks
        uint256 ready = queuedActions[id];
        require(ready != 0, ActionNotAllowed(id));
        require(ready <= block.timestamp, ActionNotAllowed(id));
        require(block.timestamp <= ready + EXPIRY_WINDOW, ActionNotAllowed(id));
        /// Effects
        queuedActions[id] = 0;
        /// Interactions
        for (uint256 i = 0; i < calls.length; i++) {
            emit CallExecuted(id, i, calls[i].target, calls[i].value, calls[i].callData);
            (bool success, ) = calls[i].target.call{value: calls[i].value}(calls[i].callData);
            require(success, ExecutionFailed(calls[i].target, calls[i].value, calls[i].callData));
        }
    }

    /// @notice Accepts native ETH transfers into the contract (or, under 7702, the EOA).
    /// @dev Required for 7702 delegates: without this, contract-initiated sends to the
    ///      delegated EOA revert because the implementation's fallback runs in place
    ///      of the EOA's no-code default behavior.
    receive() external payable {}
}
