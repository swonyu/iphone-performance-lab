#include <metal_stdlib>
using namespace metal;

// These atomics count valid invocations. They do not measure cycles, stalls or hardware occupancy.
kernel void bandwidth_probe(
    device const float *src [[buffer(0)]],
    device float *dst [[buffer(1)]],
    constant uint &elements [[buffer(2)]],
    device atomic_uint *counter [[buffer(3)]],
    uint tid [[thread_position_in_grid]])
{
    if (tid >= elements) return;
    dst[tid] = src[tid];
    atomic_fetch_add_explicit(counter, 1u, memory_order_relaxed);
}

kernel void instrumented_matmul(
    device const float *a [[buffer(0)]],
    device const float *b [[buffer(1)]],
    device float *c [[buffer(2)]],
    constant uint &rows [[buffer(3)]],
    constant uint &columns [[buffer(4)]],
    constant uint &depth [[buffer(5)]],
    device atomic_uint *counter [[buffer(6)]],
    uint tid [[thread_position_in_grid]])
{
    if (tid >= rows * columns) return;
    const uint row = tid / columns;
    const uint col = tid % columns;
    float sum = 0.0f;
    for (uint k = 0; k < depth; k++) {
        sum += a[row * depth + k] * b[k * columns + col];
    }
    c[tid] = sum;
    atomic_fetch_add_explicit(counter, 1u, memory_order_relaxed);
}

kernel void instrumented_ffn_layer(
    device const float *input [[buffer(0)]],
    device const float *weights [[buffer(1)]],
    device const float *bias [[buffer(2)]],
    device float *output [[buffer(3)]],
    constant uint &inputDim [[buffer(4)]],
    constant uint &outputDim [[buffer(5)]],
    device atomic_uint *counter [[buffer(6)]],
    uint tid [[thread_position_in_grid]])
{
    if (tid >= outputDim) return;
    float x = bias[tid];
    for (uint i = 0; i < inputDim; i++) {
        x += input[i] * weights[tid * inputDim + i];
    }
    output[tid] = x * 0.5f * (1.0f + tanh(0.7978845608f * (x + 0.044715f * x * x * x)));
    atomic_fetch_add_explicit(counter, 1u, memory_order_relaxed);
}

kernel void threadgroup_probe(
    device atomic_uint *counts [[buffer(0)]],
    constant uint &groupCount [[buffer(1)]],
    uint group [[threadgroup_position_in_grid]])
{
    if (group >= groupCount) return;
    atomic_fetch_add_explicit(counts + group, 1u, memory_order_relaxed);
}
