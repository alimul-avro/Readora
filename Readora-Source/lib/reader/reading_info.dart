import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../platform/device.dart';
import '../ui/language.dart';

/// The time, the battery and the chapter, for when nothing else is on the screen.
class ReadingInfo extends StatefulWidget {
  const ReadingInfo({super.key, required this.chapter, required this.page});

  final String chapter;
  final String page;

  @override
  State<ReadingInfo> createState() => _ReadingInfoState();
}

class _ReadingInfoState extends State<ReadingInfo> {
  Timer? _timer;
  int? _battery;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _look());
    _look();
  }

  Future<void> _look() async {
    final battery = Look.clock.value ? await Device.battery() : null;
    if (mounted) setState(() => _battery = battery);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.now());
    Widget part(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 11, color: Colors.white),
          child: child,
        ),
      ),
    );
    return IgnorePointer(
      child: Row(
        children: [
          if (Look.clock.value)
            part(
              Text.own([time, if (_battery case final b?) '$b%'].join(' · ')),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Look.chapterName.value && widget.chapter.isNotEmpty
                  ? part(
                      Text.own(
                        '${widget.chapter} · ${widget.page}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
