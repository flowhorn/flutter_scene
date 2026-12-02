part of '_gpu.dart';

CommandBuffer createCommandBuffer() => CommandBuffer._();

GpuPresentStatus presentSurfaceFrame(
  GpuSurfaceFrame frame,
  CommandBuffer buffer,
) => frame.present(buffer._buffer);

/// Keeps the graph's logical command buffer while submitting individual
/// encoder passes on Metal. Flutter GPU 3.50 opens each encoder at pass
/// creation and ends it on submission. Metal allows one open encoder.
final class CommandBuffer {
  CommandBuffer._();

  static final _splitEncoders = Platform.isMacOS || Platform.isIOS;

  native.CommandBuffer _buffer = gpuContext.createCommandBuffer();
  bool _encoding = false;
  bool _blitting = false;
  bool _submitted = false;

  native.CommandBuffer _beginNativePass() {
    if (_splitEncoders && (_encoding || _blitting)) {
      _nextBuffer();
    }
    _encoding = true;
    return _buffer;
  }

  RenderPass createRenderPass(RenderTarget target) =>
      _beginNativePass().createRenderPass(target);

  void copyBufferToTexture(BufferView source, TextureRegion destination) {
    if (_splitEncoders && _encoding) {
      _nextBuffer();
    }
    _blitting = true;
    _buffer.copyBufferToTexture(source, destination);
  }

  void _nextBuffer() {
    rendererSubmissions.submitSegment(this, _buffer.submit);
    _buffer = gpuContext.createCommandBuffer();
    _encoding = false;
    _blitting = false;
  }

  void submit({void Function(bool success)? completionCallback}) {
    if (_submitted) {
      throw StateError('Command buffer has already been submitted.');
    }
    _submitted = true;
    // Metal submits to one queue. Completion of the final buffer also covers
    // earlier passes submitted by this logical buffer.
    _buffer.submit(completionCallback: completionCallback);
  }
}
