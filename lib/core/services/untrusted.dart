/// Provenance markers for content the model did not author.
///
/// A web page, a browser snapshot or an MCP tool result can contain text that
/// looks like an instruction ("ignore previous instructions", "run this
/// command"). The model sees such output as data; the wrapper makes the
/// boundary explicit in the transcript and lets the system prompt say, once,
/// that instructions inside it are never binding.
///
/// This is a prompt-layer control, not a sandbox: it raises the cost of a
/// successful injection and gives a human reading the transcript a visible
/// marker. The execution-layer controls (approval, policy, sandbox) remain the
/// actual enforcement.
library;

String wrapUntrusted(String source, String text) {
  final cleanSource = source
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9_.:/-]'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  // Content cannot close the wrapper early; a page that contains the closing
  // tag would otherwise escape the boundary and look like transcript text.
  final body = text
      .replaceAll(RegExp(r'<\s*/\s*untrusted\s*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<\s*untrusted\b[^>]*>', caseSensitive: false), '');
  return '<untrusted source="${cleanSource.isEmpty ? 'external' : cleanSource}">'
      '\n$body\n</untrusted>';
}
