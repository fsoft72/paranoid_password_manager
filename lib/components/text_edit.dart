import 'package:flutter/material.dart';

class TextEdit extends StatefulWidget {
  final String value;
  final bool obscureText;
  final Function(String)? onChanged;
  final String placeholder;

  const TextEdit({
    super.key,
    required this.value,
    this.obscureText = false,
    this.onChanged,
    this.placeholder = "",
  });

  @override
  State<TextEdit> createState() => _TextEditState();
}

class _TextEditState extends State<TextEdit> {
  late final TextEditingController _controller;
  late bool _showPassword;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _showPassword = !widget.obscureText;
    _controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant TextEdit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text && widget.value != oldWidget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    widget.onChanged?.call(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            obscureText: !_showPassword,
            decoration: InputDecoration(hintText: widget.placeholder),
            style: const TextStyle(fontSize: 14),
          ),
        ),
        if (widget.obscureText)
          IconButton(
            icon: Icon(_showPassword ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
      ],
    );
  }
}
