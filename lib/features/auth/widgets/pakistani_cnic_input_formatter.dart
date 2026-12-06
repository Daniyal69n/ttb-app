import 'package:flutter/services.dart';

class PakistaniCnicInputFormatter extends TextInputFormatter {
  static final _nonDigits = RegExp(r'[^0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final selectionOffset = newValue.selection.extentOffset;
    final safeOffset = selectionOffset < 0
        ? newValue.text.length
        : selectionOffset.clamp(0, newValue.text.length).toInt();
    final digitsBeforeCursor = newValue.text
        .substring(0, safeOffset)
        .replaceAll(_nonDigits, '')
        .length;
    final digits = newValue.text.replaceAll(_nonDigits, '');
    final limitedDigits = digits.length > 13 ? digits.substring(0, 13) : digits;
    final formatted = _format(limitedDigits);
    final cursor = _cursorOffset(formatted, digitsBeforeCursor);

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }

  String _format(String digits) {
    final output = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index == 5 || index == 12) {
        output.write('-');
      }
      output.write(digits[index]);
    }
    return output.toString();
  }

  int _cursorOffset(String value, int digitCount) {
    if (digitCount <= 0) return 0;

    var digitsSeen = 0;
    for (var index = 0; index < value.length; index++) {
      if (value[index] != '-') {
        digitsSeen++;
      }
      if (digitsSeen == digitCount) {
        var offset = index + 1;
        if (offset < value.length && value[offset] == '-') {
          offset++;
        }
        return offset;
      }
    }
    return value.length;
  }
}
