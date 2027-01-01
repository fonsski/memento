import 'package:flutter/material.dart';

class LoadView<T extends Object> extends StatefulWidget {
  const LoadView({
    super.key,
    required this.load,
    required this.errorMessage,
    required this.builder,
  });

  final Future<T> Function() load;
  final String errorMessage;
  final Widget Function(T value) builder;

  @override
  State<LoadView<T>> createState() => _LoadViewState<T>();
}

class _LoadViewState<T extends Object> extends State<LoadView<T>> {
  late Future<T> _future;

  @override
  void initState() {
    super.initState();
    _future = Future.sync(widget.load);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return LoadFailure(
            message: widget.errorMessage,
            retry: () => setState(() {
              _future = Future.sync(widget.load);
            }),
          );
        }
        return widget.builder(snapshot.requireData);
      },
    );
  }
}

class LoadFailure extends StatelessWidget {
  const LoadFailure({super.key, required this.message, required this.retry});

  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          TextButton(onPressed: retry, child: const Text('Повторить')),
        ],
      ),
    );
  }
}
