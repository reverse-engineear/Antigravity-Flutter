// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'automation.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$PermissionGrant {
  String get id;
  String get scope;
  String get label;
  String get decision;
  bool get persistent;
  DateTime get createdAt;
  DateTime? get expiresAt;

  /// Create a copy of PermissionGrant
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $PermissionGrantCopyWith<PermissionGrant> get copyWith =>
      _$PermissionGrantCopyWithImpl<PermissionGrant>(
          this as PermissionGrant, _$identity);

  /// Serializes this PermissionGrant to a JSON map.
  Map<String, dynamic> toJson();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is PermissionGrant &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.scope, scope) || other.scope == scope) &&
            (identical(other.label, label) || other.label == label) &&
            (identical(other.decision, decision) ||
                other.decision == decision) &&
            (identical(other.persistent, persistent) ||
                other.persistent == persistent) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.expiresAt, expiresAt) ||
                other.expiresAt == expiresAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, id, scope, label, decision,
      persistent, createdAt, expiresAt);

  @override
  String toString() {
    return 'PermissionGrant(id: $id, scope: $scope, label: $label, decision: $decision, persistent: $persistent, createdAt: $createdAt, expiresAt: $expiresAt)';
  }
}

/// @nodoc
abstract mixin class $PermissionGrantCopyWith<$Res> {
  factory $PermissionGrantCopyWith(
          PermissionGrant value, $Res Function(PermissionGrant) _then) =
      _$PermissionGrantCopyWithImpl;
  @useResult
  $Res call(
      {String id,
      String scope,
      String label,
      String decision,
      bool persistent,
      DateTime createdAt,
      DateTime? expiresAt});
}

/// @nodoc
class _$PermissionGrantCopyWithImpl<$Res>
    implements $PermissionGrantCopyWith<$Res> {
  _$PermissionGrantCopyWithImpl(this._self, this._then);

  final PermissionGrant _self;
  final $Res Function(PermissionGrant) _then;

  /// Create a copy of PermissionGrant
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? scope = null,
    Object? label = null,
    Object? decision = null,
    Object? persistent = null,
    Object? createdAt = null,
    Object? expiresAt = freezed,
  }) {
    return _then(_self.copyWith(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      scope: null == scope
          ? _self.scope
          : scope // ignore: cast_nullable_to_non_nullable
              as String,
      label: null == label
          ? _self.label
          : label // ignore: cast_nullable_to_non_nullable
              as String,
      decision: null == decision
          ? _self.decision
          : decision // ignore: cast_nullable_to_non_nullable
              as String,
      persistent: null == persistent
          ? _self.persistent
          : persistent // ignore: cast_nullable_to_non_nullable
              as bool,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      expiresAt: freezed == expiresAt
          ? _self.expiresAt
          : expiresAt // ignore: cast_nullable_to_non_nullable
              as DateTime?,
    ));
  }
}

/// Adds pattern-matching-related methods to [PermissionGrant].
extension PermissionGrantPatterns on PermissionGrant {
  /// A variant of `map` that fallback to returning `orElse`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeMap<TResult extends Object?>(
    TResult Function(_PermissionGrant value)? $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _PermissionGrant() when $default != null:
        return $default(_that);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// Callbacks receives the raw object, upcasted.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case final Subclass2 value:
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult map<TResult extends Object?>(
    TResult Function(_PermissionGrant value) $default,
  ) {
    final _that = this;
    switch (_that) {
      case _PermissionGrant():
        return $default(_that);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `map` that fallback to returning `null`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? mapOrNull<TResult extends Object?>(
    TResult? Function(_PermissionGrant value)? $default,
  ) {
    final _that = this;
    switch (_that) {
      case _PermissionGrant() when $default != null:
        return $default(_that);
      case _:
        return null;
    }
  }

  /// A variant of `when` that fallback to an `orElse` callback.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeWhen<TResult extends Object?>(
    TResult Function(String id, String scope, String label, String decision,
            bool persistent, DateTime createdAt, DateTime? expiresAt)?
        $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _PermissionGrant() when $default != null:
        return $default(_that.id, _that.scope, _that.label, _that.decision,
            _that.persistent, _that.createdAt, _that.expiresAt);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// As opposed to `map`, this offers destructuring.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case Subclass2(:final field2):
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult when<TResult extends Object?>(
    TResult Function(String id, String scope, String label, String decision,
            bool persistent, DateTime createdAt, DateTime? expiresAt)
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _PermissionGrant():
        return $default(_that.id, _that.scope, _that.label, _that.decision,
            _that.persistent, _that.createdAt, _that.expiresAt);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `when` that fallback to returning `null`
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? whenOrNull<TResult extends Object?>(
    TResult? Function(String id, String scope, String label, String decision,
            bool persistent, DateTime createdAt, DateTime? expiresAt)?
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _PermissionGrant() when $default != null:
        return $default(_that.id, _that.scope, _that.label, _that.decision,
            _that.persistent, _that.createdAt, _that.expiresAt);
      case _:
        return null;
    }
  }
}

/// @nodoc
@JsonSerializable()
class _PermissionGrant extends PermissionGrant {
  const _PermissionGrant(
      {required this.id,
      required this.scope,
      required this.label,
      this.decision = 'allow',
      this.persistent = true,
      required this.createdAt,
      this.expiresAt})
      : super._();
  factory _PermissionGrant.fromJson(Map<String, dynamic> json) =>
      _$PermissionGrantFromJson(json);

  @override
  final String id;
  @override
  final String scope;
  @override
  final String label;
  @override
  @JsonKey()
  final String decision;
  @override
  @JsonKey()
  final bool persistent;
  @override
  final DateTime createdAt;
  @override
  final DateTime? expiresAt;

  /// Create a copy of PermissionGrant
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$PermissionGrantCopyWith<_PermissionGrant> get copyWith =>
      __$PermissionGrantCopyWithImpl<_PermissionGrant>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$PermissionGrantToJson(
      this,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _PermissionGrant &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.scope, scope) || other.scope == scope) &&
            (identical(other.label, label) || other.label == label) &&
            (identical(other.decision, decision) ||
                other.decision == decision) &&
            (identical(other.persistent, persistent) ||
                other.persistent == persistent) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.expiresAt, expiresAt) ||
                other.expiresAt == expiresAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, id, scope, label, decision,
      persistent, createdAt, expiresAt);

  @override
  String toString() {
    return 'PermissionGrant(id: $id, scope: $scope, label: $label, decision: $decision, persistent: $persistent, createdAt: $createdAt, expiresAt: $expiresAt)';
  }
}

/// @nodoc
abstract mixin class _$PermissionGrantCopyWith<$Res>
    implements $PermissionGrantCopyWith<$Res> {
  factory _$PermissionGrantCopyWith(
          _PermissionGrant value, $Res Function(_PermissionGrant) _then) =
      __$PermissionGrantCopyWithImpl;
  @override
  @useResult
  $Res call(
      {String id,
      String scope,
      String label,
      String decision,
      bool persistent,
      DateTime createdAt,
      DateTime? expiresAt});
}

/// @nodoc
class __$PermissionGrantCopyWithImpl<$Res>
    implements _$PermissionGrantCopyWith<$Res> {
  __$PermissionGrantCopyWithImpl(this._self, this._then);

  final _PermissionGrant _self;
  final $Res Function(_PermissionGrant) _then;

  /// Create a copy of PermissionGrant
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? id = null,
    Object? scope = null,
    Object? label = null,
    Object? decision = null,
    Object? persistent = null,
    Object? createdAt = null,
    Object? expiresAt = freezed,
  }) {
    return _then(_PermissionGrant(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      scope: null == scope
          ? _self.scope
          : scope // ignore: cast_nullable_to_non_nullable
              as String,
      label: null == label
          ? _self.label
          : label // ignore: cast_nullable_to_non_nullable
              as String,
      decision: null == decision
          ? _self.decision
          : decision // ignore: cast_nullable_to_non_nullable
              as String,
      persistent: null == persistent
          ? _self.persistent
          : persistent // ignore: cast_nullable_to_non_nullable
              as bool,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      expiresAt: freezed == expiresAt
          ? _self.expiresAt
          : expiresAt // ignore: cast_nullable_to_non_nullable
              as DateTime?,
    ));
  }
}

/// @nodoc
mixin _$ScheduleItem {
  String get id;
  String get prompt;
  String get title;
  String get recurrence;
  DateTime get nextRun;
  bool get enabled;
  String get conversationId;
  DateTime get createdAt;
  int get runs;
  String get lastStatus;

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $ScheduleItemCopyWith<ScheduleItem> get copyWith =>
      _$ScheduleItemCopyWithImpl<ScheduleItem>(
          this as ScheduleItem, _$identity);

  /// Serializes this ScheduleItem to a JSON map.
  Map<String, dynamic> toJson();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is ScheduleItem &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.prompt, prompt) || other.prompt == prompt) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.recurrence, recurrence) ||
                other.recurrence == recurrence) &&
            (identical(other.nextRun, nextRun) || other.nextRun == nextRun) &&
            (identical(other.enabled, enabled) || other.enabled == enabled) &&
            (identical(other.conversationId, conversationId) ||
                other.conversationId == conversationId) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.runs, runs) || other.runs == runs) &&
            (identical(other.lastStatus, lastStatus) ||
                other.lastStatus == lastStatus));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, id, prompt, title, recurrence,
      nextRun, enabled, conversationId, createdAt, runs, lastStatus);

  @override
  String toString() {
    return 'ScheduleItem(id: $id, prompt: $prompt, title: $title, recurrence: $recurrence, nextRun: $nextRun, enabled: $enabled, conversationId: $conversationId, createdAt: $createdAt, runs: $runs, lastStatus: $lastStatus)';
  }
}

/// @nodoc
abstract mixin class $ScheduleItemCopyWith<$Res> {
  factory $ScheduleItemCopyWith(
          ScheduleItem value, $Res Function(ScheduleItem) _then) =
      _$ScheduleItemCopyWithImpl;
  @useResult
  $Res call(
      {String id,
      String prompt,
      String title,
      String recurrence,
      DateTime nextRun,
      bool enabled,
      String conversationId,
      DateTime createdAt,
      int runs,
      String lastStatus});
}

/// @nodoc
class _$ScheduleItemCopyWithImpl<$Res> implements $ScheduleItemCopyWith<$Res> {
  _$ScheduleItemCopyWithImpl(this._self, this._then);

  final ScheduleItem _self;
  final $Res Function(ScheduleItem) _then;

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? prompt = null,
    Object? title = null,
    Object? recurrence = null,
    Object? nextRun = null,
    Object? enabled = null,
    Object? conversationId = null,
    Object? createdAt = null,
    Object? runs = null,
    Object? lastStatus = null,
  }) {
    return _then(_self.copyWith(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      prompt: null == prompt
          ? _self.prompt
          : prompt // ignore: cast_nullable_to_non_nullable
              as String,
      title: null == title
          ? _self.title
          : title // ignore: cast_nullable_to_non_nullable
              as String,
      recurrence: null == recurrence
          ? _self.recurrence
          : recurrence // ignore: cast_nullable_to_non_nullable
              as String,
      nextRun: null == nextRun
          ? _self.nextRun
          : nextRun // ignore: cast_nullable_to_non_nullable
              as DateTime,
      enabled: null == enabled
          ? _self.enabled
          : enabled // ignore: cast_nullable_to_non_nullable
              as bool,
      conversationId: null == conversationId
          ? _self.conversationId
          : conversationId // ignore: cast_nullable_to_non_nullable
              as String,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      runs: null == runs
          ? _self.runs
          : runs // ignore: cast_nullable_to_non_nullable
              as int,
      lastStatus: null == lastStatus
          ? _self.lastStatus
          : lastStatus // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// Adds pattern-matching-related methods to [ScheduleItem].
extension ScheduleItemPatterns on ScheduleItem {
  /// A variant of `map` that fallback to returning `orElse`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeMap<TResult extends Object?>(
    TResult Function(_ScheduleItem value)? $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _ScheduleItem() when $default != null:
        return $default(_that);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// Callbacks receives the raw object, upcasted.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case final Subclass2 value:
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult map<TResult extends Object?>(
    TResult Function(_ScheduleItem value) $default,
  ) {
    final _that = this;
    switch (_that) {
      case _ScheduleItem():
        return $default(_that);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `map` that fallback to returning `null`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? mapOrNull<TResult extends Object?>(
    TResult? Function(_ScheduleItem value)? $default,
  ) {
    final _that = this;
    switch (_that) {
      case _ScheduleItem() when $default != null:
        return $default(_that);
      case _:
        return null;
    }
  }

  /// A variant of `when` that fallback to an `orElse` callback.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeWhen<TResult extends Object?>(
    TResult Function(
            String id,
            String prompt,
            String title,
            String recurrence,
            DateTime nextRun,
            bool enabled,
            String conversationId,
            DateTime createdAt,
            int runs,
            String lastStatus)?
        $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _ScheduleItem() when $default != null:
        return $default(
            _that.id,
            _that.prompt,
            _that.title,
            _that.recurrence,
            _that.nextRun,
            _that.enabled,
            _that.conversationId,
            _that.createdAt,
            _that.runs,
            _that.lastStatus);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// As opposed to `map`, this offers destructuring.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case Subclass2(:final field2):
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult when<TResult extends Object?>(
    TResult Function(
            String id,
            String prompt,
            String title,
            String recurrence,
            DateTime nextRun,
            bool enabled,
            String conversationId,
            DateTime createdAt,
            int runs,
            String lastStatus)
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _ScheduleItem():
        return $default(
            _that.id,
            _that.prompt,
            _that.title,
            _that.recurrence,
            _that.nextRun,
            _that.enabled,
            _that.conversationId,
            _that.createdAt,
            _that.runs,
            _that.lastStatus);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `when` that fallback to returning `null`
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? whenOrNull<TResult extends Object?>(
    TResult? Function(
            String id,
            String prompt,
            String title,
            String recurrence,
            DateTime nextRun,
            bool enabled,
            String conversationId,
            DateTime createdAt,
            int runs,
            String lastStatus)?
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _ScheduleItem() when $default != null:
        return $default(
            _that.id,
            _that.prompt,
            _that.title,
            _that.recurrence,
            _that.nextRun,
            _that.enabled,
            _that.conversationId,
            _that.createdAt,
            _that.runs,
            _that.lastStatus);
      case _:
        return null;
    }
  }
}

/// @nodoc
@JsonSerializable()
class _ScheduleItem extends ScheduleItem {
  const _ScheduleItem(
      {required this.id,
      required this.prompt,
      this.title = '',
      this.recurrence = 'once',
      required this.nextRun,
      this.enabled = true,
      this.conversationId = '',
      required this.createdAt,
      this.runs = 0,
      this.lastStatus = ''})
      : super._();
  factory _ScheduleItem.fromJson(Map<String, dynamic> json) =>
      _$ScheduleItemFromJson(json);

  @override
  final String id;
  @override
  final String prompt;
  @override
  @JsonKey()
  final String title;
  @override
  @JsonKey()
  final String recurrence;
  @override
  final DateTime nextRun;
  @override
  @JsonKey()
  final bool enabled;
  @override
  @JsonKey()
  final String conversationId;
  @override
  final DateTime createdAt;
  @override
  @JsonKey()
  final int runs;
  @override
  @JsonKey()
  final String lastStatus;

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$ScheduleItemCopyWith<_ScheduleItem> get copyWith =>
      __$ScheduleItemCopyWithImpl<_ScheduleItem>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$ScheduleItemToJson(
      this,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _ScheduleItem &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.prompt, prompt) || other.prompt == prompt) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.recurrence, recurrence) ||
                other.recurrence == recurrence) &&
            (identical(other.nextRun, nextRun) || other.nextRun == nextRun) &&
            (identical(other.enabled, enabled) || other.enabled == enabled) &&
            (identical(other.conversationId, conversationId) ||
                other.conversationId == conversationId) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.runs, runs) || other.runs == runs) &&
            (identical(other.lastStatus, lastStatus) ||
                other.lastStatus == lastStatus));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, id, prompt, title, recurrence,
      nextRun, enabled, conversationId, createdAt, runs, lastStatus);

  @override
  String toString() {
    return 'ScheduleItem(id: $id, prompt: $prompt, title: $title, recurrence: $recurrence, nextRun: $nextRun, enabled: $enabled, conversationId: $conversationId, createdAt: $createdAt, runs: $runs, lastStatus: $lastStatus)';
  }
}

/// @nodoc
abstract mixin class _$ScheduleItemCopyWith<$Res>
    implements $ScheduleItemCopyWith<$Res> {
  factory _$ScheduleItemCopyWith(
          _ScheduleItem value, $Res Function(_ScheduleItem) _then) =
      __$ScheduleItemCopyWithImpl;
  @override
  @useResult
  $Res call(
      {String id,
      String prompt,
      String title,
      String recurrence,
      DateTime nextRun,
      bool enabled,
      String conversationId,
      DateTime createdAt,
      int runs,
      String lastStatus});
}

/// @nodoc
class __$ScheduleItemCopyWithImpl<$Res>
    implements _$ScheduleItemCopyWith<$Res> {
  __$ScheduleItemCopyWithImpl(this._self, this._then);

  final _ScheduleItem _self;
  final $Res Function(_ScheduleItem) _then;

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? id = null,
    Object? prompt = null,
    Object? title = null,
    Object? recurrence = null,
    Object? nextRun = null,
    Object? enabled = null,
    Object? conversationId = null,
    Object? createdAt = null,
    Object? runs = null,
    Object? lastStatus = null,
  }) {
    return _then(_ScheduleItem(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      prompt: null == prompt
          ? _self.prompt
          : prompt // ignore: cast_nullable_to_non_nullable
              as String,
      title: null == title
          ? _self.title
          : title // ignore: cast_nullable_to_non_nullable
              as String,
      recurrence: null == recurrence
          ? _self.recurrence
          : recurrence // ignore: cast_nullable_to_non_nullable
              as String,
      nextRun: null == nextRun
          ? _self.nextRun
          : nextRun // ignore: cast_nullable_to_non_nullable
              as DateTime,
      enabled: null == enabled
          ? _self.enabled
          : enabled // ignore: cast_nullable_to_non_nullable
              as bool,
      conversationId: null == conversationId
          ? _self.conversationId
          : conversationId // ignore: cast_nullable_to_non_nullable
              as String,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      runs: null == runs
          ? _self.runs
          : runs // ignore: cast_nullable_to_non_nullable
              as int,
      lastStatus: null == lastStatus
          ? _self.lastStatus
          : lastStatus // ignore: cast_nullable_to_non_nullable
              as String,
    ));
  }
}

/// @nodoc
mixin _$MemoryEntry {
  String get id;
  String get text;
  String get scope;
  List<String> get tags;
  DateTime get createdAt;
  DateTime get updatedAt;
  int get uses;

  /// Create a copy of MemoryEntry
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $MemoryEntryCopyWith<MemoryEntry> get copyWith =>
      _$MemoryEntryCopyWithImpl<MemoryEntry>(this as MemoryEntry, _$identity);

  /// Serializes this MemoryEntry to a JSON map.
  Map<String, dynamic> toJson();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is MemoryEntry &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.text, text) || other.text == text) &&
            (identical(other.scope, scope) || other.scope == scope) &&
            const DeepCollectionEquality().equals(other.tags, tags) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.updatedAt, updatedAt) ||
                other.updatedAt == updatedAt) &&
            (identical(other.uses, uses) || other.uses == uses));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, id, text, scope,
      const DeepCollectionEquality().hash(tags), createdAt, updatedAt, uses);

  @override
  String toString() {
    return 'MemoryEntry(id: $id, text: $text, scope: $scope, tags: $tags, createdAt: $createdAt, updatedAt: $updatedAt, uses: $uses)';
  }
}

/// @nodoc
abstract mixin class $MemoryEntryCopyWith<$Res> {
  factory $MemoryEntryCopyWith(
          MemoryEntry value, $Res Function(MemoryEntry) _then) =
      _$MemoryEntryCopyWithImpl;
  @useResult
  $Res call(
      {String id,
      String text,
      String scope,
      List<String> tags,
      DateTime createdAt,
      DateTime updatedAt,
      int uses});
}

/// @nodoc
class _$MemoryEntryCopyWithImpl<$Res> implements $MemoryEntryCopyWith<$Res> {
  _$MemoryEntryCopyWithImpl(this._self, this._then);

  final MemoryEntry _self;
  final $Res Function(MemoryEntry) _then;

  /// Create a copy of MemoryEntry
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? text = null,
    Object? scope = null,
    Object? tags = null,
    Object? createdAt = null,
    Object? updatedAt = null,
    Object? uses = null,
  }) {
    return _then(_self.copyWith(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      text: null == text
          ? _self.text
          : text // ignore: cast_nullable_to_non_nullable
              as String,
      scope: null == scope
          ? _self.scope
          : scope // ignore: cast_nullable_to_non_nullable
              as String,
      tags: null == tags
          ? _self.tags
          : tags // ignore: cast_nullable_to_non_nullable
              as List<String>,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      updatedAt: null == updatedAt
          ? _self.updatedAt
          : updatedAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      uses: null == uses
          ? _self.uses
          : uses // ignore: cast_nullable_to_non_nullable
              as int,
    ));
  }
}

/// Adds pattern-matching-related methods to [MemoryEntry].
extension MemoryEntryPatterns on MemoryEntry {
  /// A variant of `map` that fallback to returning `orElse`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeMap<TResult extends Object?>(
    TResult Function(_MemoryEntry value)? $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _MemoryEntry() when $default != null:
        return $default(_that);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// Callbacks receives the raw object, upcasted.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case final Subclass2 value:
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult map<TResult extends Object?>(
    TResult Function(_MemoryEntry value) $default,
  ) {
    final _that = this;
    switch (_that) {
      case _MemoryEntry():
        return $default(_that);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `map` that fallback to returning `null`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? mapOrNull<TResult extends Object?>(
    TResult? Function(_MemoryEntry value)? $default,
  ) {
    final _that = this;
    switch (_that) {
      case _MemoryEntry() when $default != null:
        return $default(_that);
      case _:
        return null;
    }
  }

  /// A variant of `when` that fallback to an `orElse` callback.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeWhen<TResult extends Object?>(
    TResult Function(String id, String text, String scope, List<String> tags,
            DateTime createdAt, DateTime updatedAt, int uses)?
        $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _MemoryEntry() when $default != null:
        return $default(_that.id, _that.text, _that.scope, _that.tags,
            _that.createdAt, _that.updatedAt, _that.uses);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// As opposed to `map`, this offers destructuring.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case Subclass2(:final field2):
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult when<TResult extends Object?>(
    TResult Function(String id, String text, String scope, List<String> tags,
            DateTime createdAt, DateTime updatedAt, int uses)
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _MemoryEntry():
        return $default(_that.id, _that.text, _that.scope, _that.tags,
            _that.createdAt, _that.updatedAt, _that.uses);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `when` that fallback to returning `null`
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? whenOrNull<TResult extends Object?>(
    TResult? Function(String id, String text, String scope, List<String> tags,
            DateTime createdAt, DateTime updatedAt, int uses)?
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _MemoryEntry() when $default != null:
        return $default(_that.id, _that.text, _that.scope, _that.tags,
            _that.createdAt, _that.updatedAt, _that.uses);
      case _:
        return null;
    }
  }
}

/// @nodoc
@JsonSerializable()
class _MemoryEntry extends MemoryEntry {
  const _MemoryEntry(
      {required this.id,
      required this.text,
      this.scope = 'workspace',
      final List<String> tags = const <String>[],
      required this.createdAt,
      required this.updatedAt,
      this.uses = 0})
      : _tags = tags,
        super._();
  factory _MemoryEntry.fromJson(Map<String, dynamic> json) =>
      _$MemoryEntryFromJson(json);

  @override
  final String id;
  @override
  final String text;
  @override
  @JsonKey()
  final String scope;
  final List<String> _tags;
  @override
  @JsonKey()
  List<String> get tags {
    if (_tags is EqualUnmodifiableListView) return _tags;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_tags);
  }

  @override
  final DateTime createdAt;
  @override
  final DateTime updatedAt;
  @override
  @JsonKey()
  final int uses;

  /// Create a copy of MemoryEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$MemoryEntryCopyWith<_MemoryEntry> get copyWith =>
      __$MemoryEntryCopyWithImpl<_MemoryEntry>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$MemoryEntryToJson(
      this,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _MemoryEntry &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.text, text) || other.text == text) &&
            (identical(other.scope, scope) || other.scope == scope) &&
            const DeepCollectionEquality().equals(other._tags, _tags) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.updatedAt, updatedAt) ||
                other.updatedAt == updatedAt) &&
            (identical(other.uses, uses) || other.uses == uses));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, id, text, scope,
      const DeepCollectionEquality().hash(_tags), createdAt, updatedAt, uses);

  @override
  String toString() {
    return 'MemoryEntry(id: $id, text: $text, scope: $scope, tags: $tags, createdAt: $createdAt, updatedAt: $updatedAt, uses: $uses)';
  }
}

/// @nodoc
abstract mixin class _$MemoryEntryCopyWith<$Res>
    implements $MemoryEntryCopyWith<$Res> {
  factory _$MemoryEntryCopyWith(
          _MemoryEntry value, $Res Function(_MemoryEntry) _then) =
      __$MemoryEntryCopyWithImpl;
  @override
  @useResult
  $Res call(
      {String id,
      String text,
      String scope,
      List<String> tags,
      DateTime createdAt,
      DateTime updatedAt,
      int uses});
}

/// @nodoc
class __$MemoryEntryCopyWithImpl<$Res> implements _$MemoryEntryCopyWith<$Res> {
  __$MemoryEntryCopyWithImpl(this._self, this._then);

  final _MemoryEntry _self;
  final $Res Function(_MemoryEntry) _then;

  /// Create a copy of MemoryEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? id = null,
    Object? text = null,
    Object? scope = null,
    Object? tags = null,
    Object? createdAt = null,
    Object? updatedAt = null,
    Object? uses = null,
  }) {
    return _then(_MemoryEntry(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      text: null == text
          ? _self.text
          : text // ignore: cast_nullable_to_non_nullable
              as String,
      scope: null == scope
          ? _self.scope
          : scope // ignore: cast_nullable_to_non_nullable
              as String,
      tags: null == tags
          ? _self._tags
          : tags // ignore: cast_nullable_to_non_nullable
              as List<String>,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      updatedAt: null == updatedAt
          ? _self.updatedAt
          : updatedAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
      uses: null == uses
          ? _self.uses
          : uses // ignore: cast_nullable_to_non_nullable
              as int,
    ));
  }
}

/// @nodoc
mixin _$InboxItem {
  String get id;
  String get title;
  String get body;
  String get kind;
  String get source;
  bool get read;
  DateTime get createdAt;

  /// Create a copy of InboxItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $InboxItemCopyWith<InboxItem> get copyWith =>
      _$InboxItemCopyWithImpl<InboxItem>(this as InboxItem, _$identity);

  /// Serializes this InboxItem to a JSON map.
  Map<String, dynamic> toJson();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is InboxItem &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.body, body) || other.body == body) &&
            (identical(other.kind, kind) || other.kind == kind) &&
            (identical(other.source, source) || other.source == source) &&
            (identical(other.read, read) || other.read == read) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, id, title, body, kind, source, read, createdAt);

  @override
  String toString() {
    return 'InboxItem(id: $id, title: $title, body: $body, kind: $kind, source: $source, read: $read, createdAt: $createdAt)';
  }
}

/// @nodoc
abstract mixin class $InboxItemCopyWith<$Res> {
  factory $InboxItemCopyWith(InboxItem value, $Res Function(InboxItem) _then) =
      _$InboxItemCopyWithImpl;
  @useResult
  $Res call(
      {String id,
      String title,
      String body,
      String kind,
      String source,
      bool read,
      DateTime createdAt});
}

/// @nodoc
class _$InboxItemCopyWithImpl<$Res> implements $InboxItemCopyWith<$Res> {
  _$InboxItemCopyWithImpl(this._self, this._then);

  final InboxItem _self;
  final $Res Function(InboxItem) _then;

  /// Create a copy of InboxItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? title = null,
    Object? body = null,
    Object? kind = null,
    Object? source = null,
    Object? read = null,
    Object? createdAt = null,
  }) {
    return _then(_self.copyWith(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      title: null == title
          ? _self.title
          : title // ignore: cast_nullable_to_non_nullable
              as String,
      body: null == body
          ? _self.body
          : body // ignore: cast_nullable_to_non_nullable
              as String,
      kind: null == kind
          ? _self.kind
          : kind // ignore: cast_nullable_to_non_nullable
              as String,
      source: null == source
          ? _self.source
          : source // ignore: cast_nullable_to_non_nullable
              as String,
      read: null == read
          ? _self.read
          : read // ignore: cast_nullable_to_non_nullable
              as bool,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
    ));
  }
}

/// Adds pattern-matching-related methods to [InboxItem].
extension InboxItemPatterns on InboxItem {
  /// A variant of `map` that fallback to returning `orElse`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeMap<TResult extends Object?>(
    TResult Function(_InboxItem value)? $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _InboxItem() when $default != null:
        return $default(_that);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// Callbacks receives the raw object, upcasted.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case final Subclass2 value:
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult map<TResult extends Object?>(
    TResult Function(_InboxItem value) $default,
  ) {
    final _that = this;
    switch (_that) {
      case _InboxItem():
        return $default(_that);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `map` that fallback to returning `null`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? mapOrNull<TResult extends Object?>(
    TResult? Function(_InboxItem value)? $default,
  ) {
    final _that = this;
    switch (_that) {
      case _InboxItem() when $default != null:
        return $default(_that);
      case _:
        return null;
    }
  }

  /// A variant of `when` that fallback to an `orElse` callback.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeWhen<TResult extends Object?>(
    TResult Function(String id, String title, String body, String kind,
            String source, bool read, DateTime createdAt)?
        $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _InboxItem() when $default != null:
        return $default(_that.id, _that.title, _that.body, _that.kind,
            _that.source, _that.read, _that.createdAt);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// As opposed to `map`, this offers destructuring.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case Subclass2(:final field2):
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult when<TResult extends Object?>(
    TResult Function(String id, String title, String body, String kind,
            String source, bool read, DateTime createdAt)
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _InboxItem():
        return $default(_that.id, _that.title, _that.body, _that.kind,
            _that.source, _that.read, _that.createdAt);
      case _:
        throw StateError('Unexpected subclass');
    }
  }

  /// A variant of `when` that fallback to returning `null`
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? whenOrNull<TResult extends Object?>(
    TResult? Function(String id, String title, String body, String kind,
            String source, bool read, DateTime createdAt)?
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _InboxItem() when $default != null:
        return $default(_that.id, _that.title, _that.body, _that.kind,
            _that.source, _that.read, _that.createdAt);
      case _:
        return null;
    }
  }
}

/// @nodoc
@JsonSerializable()
class _InboxItem extends InboxItem {
  const _InboxItem(
      {required this.id,
      required this.title,
      this.body = '',
      this.kind = 'note',
      this.source = '',
      this.read = false,
      required this.createdAt})
      : super._();
  factory _InboxItem.fromJson(Map<String, dynamic> json) =>
      _$InboxItemFromJson(json);

  @override
  final String id;
  @override
  final String title;
  @override
  @JsonKey()
  final String body;
  @override
  @JsonKey()
  final String kind;
  @override
  @JsonKey()
  final String source;
  @override
  @JsonKey()
  final bool read;
  @override
  final DateTime createdAt;

  /// Create a copy of InboxItem
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$InboxItemCopyWith<_InboxItem> get copyWith =>
      __$InboxItemCopyWithImpl<_InboxItem>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$InboxItemToJson(
      this,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _InboxItem &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.body, body) || other.body == body) &&
            (identical(other.kind, kind) || other.kind == kind) &&
            (identical(other.source, source) || other.source == source) &&
            (identical(other.read, read) || other.read == read) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, id, title, body, kind, source, read, createdAt);

  @override
  String toString() {
    return 'InboxItem(id: $id, title: $title, body: $body, kind: $kind, source: $source, read: $read, createdAt: $createdAt)';
  }
}

/// @nodoc
abstract mixin class _$InboxItemCopyWith<$Res>
    implements $InboxItemCopyWith<$Res> {
  factory _$InboxItemCopyWith(
          _InboxItem value, $Res Function(_InboxItem) _then) =
      __$InboxItemCopyWithImpl;
  @override
  @useResult
  $Res call(
      {String id,
      String title,
      String body,
      String kind,
      String source,
      bool read,
      DateTime createdAt});
}

/// @nodoc
class __$InboxItemCopyWithImpl<$Res> implements _$InboxItemCopyWith<$Res> {
  __$InboxItemCopyWithImpl(this._self, this._then);

  final _InboxItem _self;
  final $Res Function(_InboxItem) _then;

  /// Create a copy of InboxItem
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? id = null,
    Object? title = null,
    Object? body = null,
    Object? kind = null,
    Object? source = null,
    Object? read = null,
    Object? createdAt = null,
  }) {
    return _then(_InboxItem(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      title: null == title
          ? _self.title
          : title // ignore: cast_nullable_to_non_nullable
              as String,
      body: null == body
          ? _self.body
          : body // ignore: cast_nullable_to_non_nullable
              as String,
      kind: null == kind
          ? _self.kind
          : kind // ignore: cast_nullable_to_non_nullable
              as String,
      source: null == source
          ? _self.source
          : source // ignore: cast_nullable_to_non_nullable
              as String,
      read: null == read
          ? _self.read
          : read // ignore: cast_nullable_to_non_nullable
              as bool,
      createdAt: null == createdAt
          ? _self.createdAt
          : createdAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
    ));
  }
}

// dart format on
