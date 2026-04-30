pragma solidity ^0.8.26;

/// @title IGlade
/// @notice Interface for the Glade timelock contract that schedules and executes batched calls
///         after a configurable delay.
interface IGlade {
    /// @notice Emitted when a call is scheduled as part of operation `id`.
    /// @param id unique identifier for the operation
    /// @param index index of the call within the operation, non zero if not first call in a batch
    /// @param target the address of the contract to call
    /// @param value the amount of native asset to send with the call
    /// @param data the calldata to send with the call
    /// @param salt the salt to be used in the operation
    /// @param delay the delay before the operation becomes valid
    event CallScheduled(
        bytes32 indexed id,
        uint256 indexed index,
        address indexed target,
        uint256 value,
        bytes data,
        bytes32 salt,
        uint256 delay
    );

    /// @notice Emitted when a call is performed as part of operation `id`.
    /// @param id unique identifier for the operation
    /// @param index index of the call within the operation, non zero if not first call in a batch
    /// @param target the address of the contract called
    /// @param value the amount of native asset sent with the call
    /// @param data the calldata sent with the call
    event CallExecuted(
        bytes32 indexed id,
        uint256 indexed index,
        address target,
        uint256 value,
        bytes data
    );

    /// @notice Emitted when the minimum delay is updated.
    /// @param _previousDelay the previous minimum delay value
    /// @param _currentDelay the new minimum delay value
    event DelayUpdated(
        uint256 _previousDelay,
        uint256 _currentDelay
    );

    /// @notice Thrown when an operation is submitted with no calls to schedule or execute.
    error EmptyCalls();

    /// @notice Thrown when attempting to schedule an operation whose id is already queued.
    /// @param id unique identifier of the operation that is already queued
    error ActionAlreadyQueued(bytes32 id);

    /// @notice Thrown when attempting to execute an operation that is not queued, not yet
    ///         ready, or otherwise not permitted to run.
    /// @param id unique identifier of the operation that is not allowed to execute
    error ActionNotAllowed(bytes32 id);

    /// @notice Thrown when one of the underlying calls in an executed operation reverts.
    /// @param target the address of the contract that was called
    /// @param value the amount of native asset that was sent with the call
    /// @param callData the calldata that was sent with the call
    error ExecutionFailed(address target, uint256 value, bytes callData);

    /// @notice Thrown when the minimum delay is set to or initialized with zero.
    error MinDelayNull();

    /// @notice Thrown when a caller is not authorized to invoke a privileged function.
    /// @dev Privileged functions accept only self-calls (`msg.sender == address(this)`),
    ///      which in a 7702 delegation context corresponds to the delegating EOA itself.
    error Unauthorized();
}