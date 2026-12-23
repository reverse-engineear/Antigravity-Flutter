// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'backend_models.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$RustBackendInfo {

  String get name;

  String get version;

  int get protocol;

  String get platform;

  String get arch;

  List<String> get methods;

  /// Create a copy of RustBackendInfo
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $RustBackendInfoCopyWith<RustBackendInfo> get copyWith =>
      _$RustBackendInfoCopyWithImpl<RustBackendInfo>(
          this as RustBackendInfo, _$identity);

  /// Serializes this RustBackendInfo to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is RustBackendInfo &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.version, version) || other.version == version) &&
            (identical(other.protocol, protocol) ||
                other.protocol == protocol) &&
            (identical(other.platform, platform) ||
                other.platform == platform) &&
            (identical(other.arch, arch) || other.arch == arch) &&
            const DeepCollectionEquality().equals(other.methods, methods));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          name,
          version,
          protocol,
          platform,
          arch,
          const DeepCollectionEquality().hash(methods));

  @override
  String toString() {
    return 'RustBackendInfo(name: $name, version: $version, protocol: $protocol, platform: $platform, arch: $arch, methods: $methods)';
  }


}

/// @nodoc
abstract mixin class $RustBackendInfoCopyWith<$Res> {
  factory $RustBackendInfoCopyWith(RustBackendInfo value,
      $Res Function(RustBackendInfo) _then) = _$RustBackendInfoCopyWithImpl;

  @useResult
  $Res call({
    String name, String version, int protocol, String platform, String arch, List<
        String> methods
  });


}

/// @nodoc
class _$RustBackendInfoCopyWithImpl<$Res>
    implements $RustBackendInfoCopyWith<$Res> {
  _$RustBackendInfoCopyWithImpl(this._self, this._then);

  final RustBackendInfo _self;
  final $Res Function(RustBackendInfo) _then;

  /// Create a copy of RustBackendInfo
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? name = null, Object? version = null, Object? protocol = null, Object? platform = null, Object? arch = null, Object? methods = null,}) {
    return _then(_self.copyWith(
      name: null == name
          ? _self.name
          : name // ignore: cast_nullable_to_non_nullable
      as String,
      version: null == version
          ? _self.version
          : version // ignore: cast_nullable_to_non_nullable
      as String,
      protocol: null == protocol
          ? _self.protocol
          : protocol // ignore: cast_nullable_to_non_nullable
      as int,
      platform: null == platform
          ? _self.platform
          : platform // ignore: cast_nullable_to_non_nullable
      as String,
      arch: null == arch
          ? _self.arch
          : arch // ignore: cast_nullable_to_non_nullable
      as String,
      methods: null == methods
          ? _self.methods
          : methods // ignore: cast_nullable_to_non_nullable
      as List<String>,
    ));
  }

}


/// Adds pattern-matching-related methods to [RustBackendInfo].
extension RustBackendInfoPatterns on RustBackendInfo {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _RustBackendInfo value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _RustBackendInfo() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _RustBackendInfo value) $default,){
  final _that = this;
  switch (_that) {
  case _RustBackendInfo():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _RustBackendInfo value)? $default,){
  final _that = this;
  switch (_that) {
  case _RustBackendInfo() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name, String version, int protocol, String platform, String arch, List<String> methods)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _RustBackendInfo() when $default != null:
  return $default(_that.name,_that.version,_that.protocol,_that.platform,_that.arch,_that.methods);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name, String version, int protocol, String platform, String arch, List<String> methods) $default,) {final _that = this;
  switch (_that) {
  case _RustBackendInfo():
  return $default(_that.name,_that.version,_that.protocol,_that.platform,_that.arch,_that.methods);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name, String version, int protocol, String platform, String arch, List<String> methods)? $default,) {final _that = this;
  switch (_that) {
  case _RustBackendInfo() when $default != null:
  return $default(_that.name,_that.version,_that.protocol,_that.platform,_that.arch,_that.methods);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _RustBackendInfo implements RustBackendInfo {
  const _RustBackendInfo(
      {required this.name, required this.version, this.protocol = 1, this.platform = '', this.arch = '', final List<
          String> methods = const <String>[]}) : _methods = methods;

  factory _RustBackendInfo.fromJson(Map<String, dynamic> json) =>
      _$RustBackendInfoFromJson(json);

  @override final String name;
  @override final String version;
  @override
  @JsonKey()
  final int protocol;
  @override
  @JsonKey()
  final String platform;
  @override
  @JsonKey()
  final String arch;
  final List<String> _methods;

  @override
  @JsonKey()
  List<String> get methods {
    if (_methods is EqualUnmodifiableListView) return _methods;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_methods);
  }


  /// Create a copy of RustBackendInfo
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$RustBackendInfoCopyWith<_RustBackendInfo> get copyWith =>
      __$RustBackendInfoCopyWithImpl<_RustBackendInfo>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$RustBackendInfoToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _RustBackendInfo &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.version, version) || other.version == version) &&
            (identical(other.protocol, protocol) ||
                other.protocol == protocol) &&
            (identical(other.platform, platform) ||
                other.platform == platform) &&
            (identical(other.arch, arch) || other.arch == arch) &&
            const DeepCollectionEquality().equals(other._methods, _methods));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          name,
          version,
          protocol,
          platform,
          arch,
          const DeepCollectionEquality().hash(_methods));

  @override
  String toString() {
    return 'RustBackendInfo(name: $name, version: $version, protocol: $protocol, platform: $platform, arch: $arch, methods: $methods)';
  }


}

/// @nodoc
abstract mixin class _$RustBackendInfoCopyWith<$Res>
    implements $RustBackendInfoCopyWith<$Res> {
  factory _$RustBackendInfoCopyWith(_RustBackendInfo value,
      $Res Function(_RustBackendInfo) _then) = __$RustBackendInfoCopyWithImpl;

  @override
  @useResult
  $Res call({
    String name, String version, int protocol, String platform, String arch, List<
        String> methods
  });


}

/// @nodoc
class __$RustBackendInfoCopyWithImpl<$Res>
    implements _$RustBackendInfoCopyWith<$Res> {
  __$RustBackendInfoCopyWithImpl(this._self, this._then);

  final _RustBackendInfo _self;
  final $Res Function(_RustBackendInfo) _then;

  /// Create a copy of RustBackendInfo
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? name = null, Object? version = null, Object? protocol = null, Object? platform = null, Object? arch = null, Object? methods = null,}) {
    return _then(_RustBackendInfo(
      name: null == name
          ? _self.name
          : name // ignore: cast_nullable_to_non_nullable
      as String,
      version: null == version
          ? _self.version
          : version // ignore: cast_nullable_to_non_nullable
      as String,
      protocol: null == protocol
          ? _self.protocol
          : protocol // ignore: cast_nullable_to_non_nullable
      as int,
      platform: null == platform
          ? _self.platform
          : platform // ignore: cast_nullable_to_non_nullable
      as String,
      arch: null == arch
          ? _self.arch
          : arch // ignore: cast_nullable_to_non_nullable
      as String,
      methods: null == methods
          ? _self._methods
          : methods // ignore: cast_nullable_to_non_nullable
      as List<String>,
    ));
  }


}


/// @nodoc
mixin _$BackendReadResult {

  String get path;

  String get relativePath;

  String get content;

  int get bytes;

  bool get isBinary;

  bool get truncated;

  /// Create a copy of BackendReadResult
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendReadResultCopyWith<BackendReadResult> get copyWith =>
      _$BackendReadResultCopyWithImpl<BackendReadResult>(
          this as BackendReadResult, _$identity);

  /// Serializes this BackendReadResult to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendReadResult &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.relativePath, relativePath) ||
                other.relativePath == relativePath) &&
            (identical(other.content, content) || other.content == content) &&
            (identical(other.bytes, bytes) || other.bytes == bytes) &&
            (identical(other.isBinary, isBinary) ||
                other.isBinary == isBinary) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          path,
          relativePath,
          content,
          bytes,
          isBinary,
          truncated);

  @override
  String toString() {
    return 'BackendReadResult(path: $path, relativePath: $relativePath, content: $content, bytes: $bytes, isBinary: $isBinary, truncated: $truncated)';
  }


}

/// @nodoc
abstract mixin class $BackendReadResultCopyWith<$Res> {
  factory $BackendReadResultCopyWith(BackendReadResult value,
      $Res Function(BackendReadResult) _then) = _$BackendReadResultCopyWithImpl;

  @useResult
  $Res call({
    String path, String relativePath, String content, int bytes, bool isBinary, bool truncated
  });


}

/// @nodoc
class _$BackendReadResultCopyWithImpl<$Res>
    implements $BackendReadResultCopyWith<$Res> {
  _$BackendReadResultCopyWithImpl(this._self, this._then);

  final BackendReadResult _self;
  final $Res Function(BackendReadResult) _then;

  /// Create a copy of BackendReadResult
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? path = null, Object? relativePath = null, Object? content = null, Object? bytes = null, Object? isBinary = null, Object? truncated = null,}) {
    return _then(_self.copyWith(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      relativePath: null == relativePath
          ? _self.relativePath
          : relativePath // ignore: cast_nullable_to_non_nullable
      as String,
      content: null == content
          ? _self.content
          : content // ignore: cast_nullable_to_non_nullable
      as String,
      bytes: null == bytes
          ? _self.bytes
          : bytes // ignore: cast_nullable_to_non_nullable
      as int,
      isBinary: null == isBinary
          ? _self.isBinary
          : isBinary // ignore: cast_nullable_to_non_nullable
      as bool,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendReadResult].
extension BackendReadResultPatterns on BackendReadResult {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendReadResult value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendReadResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendReadResult value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendReadResult():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendReadResult value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendReadResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String path, String relativePath, String content, int bytes, bool isBinary, bool truncated)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendReadResult() when $default != null:
  return $default(_that.path,_that.relativePath,_that.content,_that.bytes,_that.isBinary,_that.truncated);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String path, String relativePath, String content, int bytes, bool isBinary, bool truncated) $default,) {final _that = this;
  switch (_that) {
  case _BackendReadResult():
  return $default(_that.path,_that.relativePath,_that.content,_that.bytes,_that.isBinary,_that.truncated);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String path, String relativePath, String content, int bytes, bool isBinary, bool truncated)? $default,) {final _that = this;
  switch (_that) {
  case _BackendReadResult() when $default != null:
  return $default(_that.path,_that.relativePath,_that.content,_that.bytes,_that.isBinary,_that.truncated);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendReadResult implements BackendReadResult {
  const _BackendReadResult(
      {required this.path, this.relativePath = '', this.content = '', this.bytes = 0, this.isBinary = false, this.truncated = false});

  factory _BackendReadResult.fromJson(Map<String, dynamic> json) =>
      _$BackendReadResultFromJson(json);

  @override final String path;
  @override
  @JsonKey()
  final String relativePath;
  @override
  @JsonKey()
  final String content;
  @override
  @JsonKey()
  final int bytes;
  @override
  @JsonKey()
  final bool isBinary;
  @override
  @JsonKey()
  final bool truncated;

  /// Create a copy of BackendReadResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendReadResultCopyWith<_BackendReadResult> get copyWith =>
      __$BackendReadResultCopyWithImpl<_BackendReadResult>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendReadResultToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendReadResult &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.relativePath, relativePath) ||
                other.relativePath == relativePath) &&
            (identical(other.content, content) || other.content == content) &&
            (identical(other.bytes, bytes) || other.bytes == bytes) &&
            (identical(other.isBinary, isBinary) ||
                other.isBinary == isBinary) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          path,
          relativePath,
          content,
          bytes,
          isBinary,
          truncated);

  @override
  String toString() {
    return 'BackendReadResult(path: $path, relativePath: $relativePath, content: $content, bytes: $bytes, isBinary: $isBinary, truncated: $truncated)';
  }


}

/// @nodoc
abstract mixin class _$BackendReadResultCopyWith<$Res>
    implements $BackendReadResultCopyWith<$Res> {
  factory _$BackendReadResultCopyWith(_BackendReadResult value,
      $Res Function(_BackendReadResult) _then) = __$BackendReadResultCopyWithImpl;

  @override
  @useResult
  $Res call({
    String path, String relativePath, String content, int bytes, bool isBinary, bool truncated
  });


}

/// @nodoc
class __$BackendReadResultCopyWithImpl<$Res>
    implements _$BackendReadResultCopyWith<$Res> {
  __$BackendReadResultCopyWithImpl(this._self, this._then);

  final _BackendReadResult _self;
  final $Res Function(_BackendReadResult) _then;

  /// Create a copy of BackendReadResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? path = null, Object? relativePath = null, Object? content = null, Object? bytes = null, Object? isBinary = null, Object? truncated = null,}) {
    return _then(_BackendReadResult(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      relativePath: null == relativePath
          ? _self.relativePath
          : relativePath // ignore: cast_nullable_to_non_nullable
      as String,
      content: null == content
          ? _self.content
          : content // ignore: cast_nullable_to_non_nullable
      as String,
      bytes: null == bytes
          ? _self.bytes
          : bytes // ignore: cast_nullable_to_non_nullable
      as int,
      isBinary: null == isBinary
          ? _self.isBinary
          : isBinary // ignore: cast_nullable_to_non_nullable
      as bool,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
    ));
  }


}


/// @nodoc
mixin _$BackendWriteResult {

  String get path;

  String get relativePath;

  bool get created;

  int get bytes;

  /// Create a copy of BackendWriteResult
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendWriteResultCopyWith<BackendWriteResult> get copyWith =>
      _$BackendWriteResultCopyWithImpl<BackendWriteResult>(
          this as BackendWriteResult, _$identity);

  /// Serializes this BackendWriteResult to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendWriteResult &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.relativePath, relativePath) ||
                other.relativePath == relativePath) &&
            (identical(other.created, created) || other.created == created) &&
            (identical(other.bytes, bytes) || other.bytes == bytes));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, path, relativePath, created, bytes);

  @override
  String toString() {
    return 'BackendWriteResult(path: $path, relativePath: $relativePath, created: $created, bytes: $bytes)';
  }


}

/// @nodoc
abstract mixin class $BackendWriteResultCopyWith<$Res> {
  factory $BackendWriteResultCopyWith(BackendWriteResult value,
      $Res Function(BackendWriteResult) _then) = _$BackendWriteResultCopyWithImpl;

  @useResult
  $Res call({
    String path, String relativePath, bool created, int bytes
  });


}

/// @nodoc
class _$BackendWriteResultCopyWithImpl<$Res>
    implements $BackendWriteResultCopyWith<$Res> {
  _$BackendWriteResultCopyWithImpl(this._self, this._then);

  final BackendWriteResult _self;
  final $Res Function(BackendWriteResult) _then;

  /// Create a copy of BackendWriteResult
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? path = null, Object? relativePath = null, Object? created = null, Object? bytes = null,}) {
    return _then(_self.copyWith(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      relativePath: null == relativePath
          ? _self.relativePath
          : relativePath // ignore: cast_nullable_to_non_nullable
      as String,
      created: null == created
          ? _self.created
          : created // ignore: cast_nullable_to_non_nullable
      as bool,
      bytes: null == bytes
          ? _self.bytes
          : bytes // ignore: cast_nullable_to_non_nullable
      as int,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendWriteResult].
extension BackendWriteResultPatterns on BackendWriteResult {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendWriteResult value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendWriteResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendWriteResult value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendWriteResult():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendWriteResult value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendWriteResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String path, String relativePath, bool created, int bytes)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendWriteResult() when $default != null:
  return $default(_that.path,_that.relativePath,_that.created,_that.bytes);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String path, String relativePath, bool created, int bytes) $default,) {final _that = this;
  switch (_that) {
  case _BackendWriteResult():
  return $default(_that.path,_that.relativePath,_that.created,_that.bytes);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String path, String relativePath, bool created, int bytes)? $default,) {final _that = this;
  switch (_that) {
  case _BackendWriteResult() when $default != null:
  return $default(_that.path,_that.relativePath,_that.created,_that.bytes);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendWriteResult implements BackendWriteResult {
  const _BackendWriteResult(
      {required this.path, this.relativePath = '', this.created = false, this.bytes = 0});

  factory _BackendWriteResult.fromJson(Map<String, dynamic> json) =>
      _$BackendWriteResultFromJson(json);

  @override final String path;
  @override
  @JsonKey()
  final String relativePath;
  @override
  @JsonKey()
  final bool created;
  @override
  @JsonKey()
  final int bytes;

  /// Create a copy of BackendWriteResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendWriteResultCopyWith<_BackendWriteResult> get copyWith =>
      __$BackendWriteResultCopyWithImpl<_BackendWriteResult>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendWriteResultToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendWriteResult &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.relativePath, relativePath) ||
                other.relativePath == relativePath) &&
            (identical(other.created, created) || other.created == created) &&
            (identical(other.bytes, bytes) || other.bytes == bytes));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, path, relativePath, created, bytes);

  @override
  String toString() {
    return 'BackendWriteResult(path: $path, relativePath: $relativePath, created: $created, bytes: $bytes)';
  }


}

/// @nodoc
abstract mixin class _$BackendWriteResultCopyWith<$Res>
    implements $BackendWriteResultCopyWith<$Res> {
  factory _$BackendWriteResultCopyWith(_BackendWriteResult value,
      $Res Function(_BackendWriteResult) _then) = __$BackendWriteResultCopyWithImpl;

  @override
  @useResult
  $Res call({
    String path, String relativePath, bool created, int bytes
  });


}

/// @nodoc
class __$BackendWriteResultCopyWithImpl<$Res>
    implements _$BackendWriteResultCopyWith<$Res> {
  __$BackendWriteResultCopyWithImpl(this._self, this._then);

  final _BackendWriteResult _self;
  final $Res Function(_BackendWriteResult) _then;

  /// Create a copy of BackendWriteResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? path = null, Object? relativePath = null, Object? created = null, Object? bytes = null,}) {
    return _then(_BackendWriteResult(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      relativePath: null == relativePath
          ? _self.relativePath
          : relativePath // ignore: cast_nullable_to_non_nullable
      as String,
      created: null == created
          ? _self.created
          : created // ignore: cast_nullable_to_non_nullable
      as bool,
      bytes: null == bytes
          ? _self.bytes
          : bytes // ignore: cast_nullable_to_non_nullable
      as int,
    ));
  }


}


/// @nodoc
mixin _$BackendEditResult {

  String get path;

  String get relativePath;

  bool get changed;

  int get replacements;

  String get diff;

  /// Create a copy of BackendEditResult
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendEditResultCopyWith<BackendEditResult> get copyWith =>
      _$BackendEditResultCopyWithImpl<BackendEditResult>(
          this as BackendEditResult, _$identity);

  /// Serializes this BackendEditResult to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendEditResult &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.relativePath, relativePath) ||
                other.relativePath == relativePath) &&
            (identical(other.changed, changed) || other.changed == changed) &&
            (identical(other.replacements, replacements) ||
                other.replacements == replacements) &&
            (identical(other.diff, diff) || other.diff == diff));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, path, relativePath, changed, replacements, diff);

  @override
  String toString() {
    return 'BackendEditResult(path: $path, relativePath: $relativePath, changed: $changed, replacements: $replacements, diff: $diff)';
  }


}

/// @nodoc
abstract mixin class $BackendEditResultCopyWith<$Res> {
  factory $BackendEditResultCopyWith(BackendEditResult value,
      $Res Function(BackendEditResult) _then) = _$BackendEditResultCopyWithImpl;

  @useResult
  $Res call({
    String path, String relativePath, bool changed, int replacements, String diff
  });


}

/// @nodoc
class _$BackendEditResultCopyWithImpl<$Res>
    implements $BackendEditResultCopyWith<$Res> {
  _$BackendEditResultCopyWithImpl(this._self, this._then);

  final BackendEditResult _self;
  final $Res Function(BackendEditResult) _then;

  /// Create a copy of BackendEditResult
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? path = null, Object? relativePath = null, Object? changed = null, Object? replacements = null, Object? diff = null,}) {
    return _then(_self.copyWith(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      relativePath: null == relativePath
          ? _self.relativePath
          : relativePath // ignore: cast_nullable_to_non_nullable
      as String,
      changed: null == changed
          ? _self.changed
          : changed // ignore: cast_nullable_to_non_nullable
      as bool,
      replacements: null == replacements
          ? _self.replacements
          : replacements // ignore: cast_nullable_to_non_nullable
      as int,
      diff: null == diff
          ? _self.diff
          : diff // ignore: cast_nullable_to_non_nullable
      as String,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendEditResult].
extension BackendEditResultPatterns on BackendEditResult {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendEditResult value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendEditResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendEditResult value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendEditResult():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendEditResult value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendEditResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String path, String relativePath, bool changed, int replacements, String diff)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendEditResult() when $default != null:
  return $default(_that.path,_that.relativePath,_that.changed,_that.replacements,_that.diff);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String path, String relativePath, bool changed, int replacements, String diff) $default,) {final _that = this;
  switch (_that) {
  case _BackendEditResult():
  return $default(_that.path,_that.relativePath,_that.changed,_that.replacements,_that.diff);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String path, String relativePath, bool changed, int replacements, String diff)? $default,) {final _that = this;
  switch (_that) {
  case _BackendEditResult() when $default != null:
  return $default(_that.path,_that.relativePath,_that.changed,_that.replacements,_that.diff);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendEditResult implements BackendEditResult {
  const _BackendEditResult(
      {required this.path, this.relativePath = '', this.changed = false, this.replacements = 0, this.diff = ''});

  factory _BackendEditResult.fromJson(Map<String, dynamic> json) =>
      _$BackendEditResultFromJson(json);

  @override final String path;
  @override
  @JsonKey()
  final String relativePath;
  @override
  @JsonKey()
  final bool changed;
  @override
  @JsonKey()
  final int replacements;
  @override
  @JsonKey()
  final String diff;

  /// Create a copy of BackendEditResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendEditResultCopyWith<_BackendEditResult> get copyWith =>
      __$BackendEditResultCopyWithImpl<_BackendEditResult>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendEditResultToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendEditResult &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.relativePath, relativePath) ||
                other.relativePath == relativePath) &&
            (identical(other.changed, changed) || other.changed == changed) &&
            (identical(other.replacements, replacements) ||
                other.replacements == replacements) &&
            (identical(other.diff, diff) || other.diff == diff));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, path, relativePath, changed, replacements, diff);

  @override
  String toString() {
    return 'BackendEditResult(path: $path, relativePath: $relativePath, changed: $changed, replacements: $replacements, diff: $diff)';
  }


}

/// @nodoc
abstract mixin class _$BackendEditResultCopyWith<$Res>
    implements $BackendEditResultCopyWith<$Res> {
  factory _$BackendEditResultCopyWith(_BackendEditResult value,
      $Res Function(_BackendEditResult) _then) = __$BackendEditResultCopyWithImpl;

  @override
  @useResult
  $Res call({
    String path, String relativePath, bool changed, int replacements, String diff
  });


}

/// @nodoc
class __$BackendEditResultCopyWithImpl<$Res>
    implements _$BackendEditResultCopyWith<$Res> {
  __$BackendEditResultCopyWithImpl(this._self, this._then);

  final _BackendEditResult _self;
  final $Res Function(_BackendEditResult) _then;

  /// Create a copy of BackendEditResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? path = null, Object? relativePath = null, Object? changed = null, Object? replacements = null, Object? diff = null,}) {
    return _then(_BackendEditResult(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      relativePath: null == relativePath
          ? _self.relativePath
          : relativePath // ignore: cast_nullable_to_non_nullable
      as String,
      changed: null == changed
          ? _self.changed
          : changed // ignore: cast_nullable_to_non_nullable
      as bool,
      replacements: null == replacements
          ? _self.replacements
          : replacements // ignore: cast_nullable_to_non_nullable
      as int,
      diff: null == diff
          ? _self.diff
          : diff // ignore: cast_nullable_to_non_nullable
      as String,
    ));
  }


}


/// @nodoc
mixin _$BackendListEntry {

  String get name;

  String get path;

  bool get isDir;

  int get size;

  /// Create a copy of BackendListEntry
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendListEntryCopyWith<BackendListEntry> get copyWith =>
      _$BackendListEntryCopyWithImpl<BackendListEntry>(
          this as BackendListEntry, _$identity);

  /// Serializes this BackendListEntry to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendListEntry &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.isDir, isDir) || other.isDir == isDir) &&
            (identical(other.size, size) || other.size == size));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, name, path, isDir, size);

  @override
  String toString() {
    return 'BackendListEntry(name: $name, path: $path, isDir: $isDir, size: $size)';
  }


}

/// @nodoc
abstract mixin class $BackendListEntryCopyWith<$Res> {
  factory $BackendListEntryCopyWith(BackendListEntry value,
      $Res Function(BackendListEntry) _then) = _$BackendListEntryCopyWithImpl;

  @useResult
  $Res call({
    String name, String path, bool isDir, int size
  });


}

/// @nodoc
class _$BackendListEntryCopyWithImpl<$Res>
    implements $BackendListEntryCopyWith<$Res> {
  _$BackendListEntryCopyWithImpl(this._self, this._then);

  final BackendListEntry _self;
  final $Res Function(BackendListEntry) _then;

  /// Create a copy of BackendListEntry
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? name = null, Object? path = null, Object? isDir = null, Object? size = null,}) {
    return _then(_self.copyWith(
      name: null == name
          ? _self.name
          : name // ignore: cast_nullable_to_non_nullable
      as String,
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      isDir: null == isDir
          ? _self.isDir
          : isDir // ignore: cast_nullable_to_non_nullable
      as bool,
      size: null == size
          ? _self.size
          : size // ignore: cast_nullable_to_non_nullable
      as int,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendListEntry].
extension BackendListEntryPatterns on BackendListEntry {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendListEntry value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendListEntry() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendListEntry value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendListEntry():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendListEntry value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendListEntry() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name, String path, bool isDir, int size)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendListEntry() when $default != null:
  return $default(_that.name,_that.path,_that.isDir,_that.size);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name, String path, bool isDir, int size) $default,) {final _that = this;
  switch (_that) {
  case _BackendListEntry():
  return $default(_that.name,_that.path,_that.isDir,_that.size);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name, String path, bool isDir, int size)? $default,) {final _that = this;
  switch (_that) {
  case _BackendListEntry() when $default != null:
  return $default(_that.name,_that.path,_that.isDir,_that.size);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendListEntry implements BackendListEntry {
  const _BackendListEntry(
      {required this.name, required this.path, this.isDir = false, this.size = 0});

  factory _BackendListEntry.fromJson(Map<String, dynamic> json) =>
      _$BackendListEntryFromJson(json);

  @override final String name;
  @override final String path;
  @override
  @JsonKey()
  final bool isDir;
  @override
  @JsonKey()
  final int size;

  /// Create a copy of BackendListEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendListEntryCopyWith<_BackendListEntry> get copyWith =>
      __$BackendListEntryCopyWithImpl<_BackendListEntry>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendListEntryToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendListEntry &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.isDir, isDir) || other.isDir == isDir) &&
            (identical(other.size, size) || other.size == size));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, name, path, isDir, size);

  @override
  String toString() {
    return 'BackendListEntry(name: $name, path: $path, isDir: $isDir, size: $size)';
  }


}

/// @nodoc
abstract mixin class _$BackendListEntryCopyWith<$Res>
    implements $BackendListEntryCopyWith<$Res> {
  factory _$BackendListEntryCopyWith(_BackendListEntry value,
      $Res Function(_BackendListEntry) _then) = __$BackendListEntryCopyWithImpl;

  @override
  @useResult
  $Res call({
    String name, String path, bool isDir, int size
  });


}

/// @nodoc
class __$BackendListEntryCopyWithImpl<$Res>
    implements _$BackendListEntryCopyWith<$Res> {
  __$BackendListEntryCopyWithImpl(this._self, this._then);

  final _BackendListEntry _self;
  final $Res Function(_BackendListEntry) _then;

  /// Create a copy of BackendListEntry
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? name = null, Object? path = null, Object? isDir = null, Object? size = null,}) {
    return _then(_BackendListEntry(
      name: null == name
          ? _self.name
          : name // ignore: cast_nullable_to_non_nullable
      as String,
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      isDir: null == isDir
          ? _self.isDir
          : isDir // ignore: cast_nullable_to_non_nullable
      as bool,
      size: null == size
          ? _self.size
          : size // ignore: cast_nullable_to_non_nullable
      as int,
    ));
  }


}


/// @nodoc
mixin _$BackendListResult {

  String get path;

  List<BackendListEntry> get entries;

  int get total;

  bool get truncated;

  /// Create a copy of BackendListResult
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendListResultCopyWith<BackendListResult> get copyWith =>
      _$BackendListResultCopyWithImpl<BackendListResult>(
          this as BackendListResult, _$identity);

  /// Serializes this BackendListResult to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendListResult &&
            (identical(other.path, path) || other.path == path) &&
            const DeepCollectionEquality().equals(other.entries, entries) &&
            (identical(other.total, total) || other.total == total) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
      runtimeType, path, const DeepCollectionEquality().hash(entries), total,
      truncated);

  @override
  String toString() {
    return 'BackendListResult(path: $path, entries: $entries, total: $total, truncated: $truncated)';
  }


}

/// @nodoc
abstract mixin class $BackendListResultCopyWith<$Res> {
  factory $BackendListResultCopyWith(BackendListResult value,
      $Res Function(BackendListResult) _then) = _$BackendListResultCopyWithImpl;

  @useResult
  $Res call({
    String path, List<BackendListEntry> entries, int total, bool truncated
  });


}

/// @nodoc
class _$BackendListResultCopyWithImpl<$Res>
    implements $BackendListResultCopyWith<$Res> {
  _$BackendListResultCopyWithImpl(this._self, this._then);

  final BackendListResult _self;
  final $Res Function(BackendListResult) _then;

  /// Create a copy of BackendListResult
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? path = null, Object? entries = null, Object? total = null, Object? truncated = null,}) {
    return _then(_self.copyWith(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      entries: null == entries
          ? _self.entries
          : entries // ignore: cast_nullable_to_non_nullable
      as List<BackendListEntry>,
      total: null == total
          ? _self.total
          : total // ignore: cast_nullable_to_non_nullable
      as int,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendListResult].
extension BackendListResultPatterns on BackendListResult {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendListResult value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendListResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendListResult value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendListResult():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendListResult value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendListResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String path, List<BackendListEntry> entries, int total, bool truncated)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendListResult() when $default != null:
  return $default(_that.path,_that.entries,_that.total,_that.truncated);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String path, List<BackendListEntry> entries, int total, bool truncated) $default,) {final _that = this;
  switch (_that) {
  case _BackendListResult():
  return $default(_that.path,_that.entries,_that.total,_that.truncated);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String path, List<BackendListEntry> entries, int total, bool truncated)? $default,) {final _that = this;
  switch (_that) {
  case _BackendListResult() when $default != null:
  return $default(_that.path,_that.entries,_that.total,_that.truncated);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendListResult implements BackendListResult {
  const _BackendListResult(
      {this.path = '', final List<BackendListEntry> entries = const <
          BackendListEntry>[], this.total = 0, this.truncated = false})
      : _entries = entries;

  factory _BackendListResult.fromJson(Map<String, dynamic> json) =>
      _$BackendListResultFromJson(json);

  @override
  @JsonKey()
  final String path;
  final List<BackendListEntry> _entries;

  @override
  @JsonKey()
  List<BackendListEntry> get entries {
    if (_entries is EqualUnmodifiableListView) return _entries;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_entries);
  }

  @override
  @JsonKey()
  final int total;
  @override
  @JsonKey()
  final bool truncated;

  /// Create a copy of BackendListResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendListResultCopyWith<_BackendListResult> get copyWith =>
      __$BackendListResultCopyWithImpl<_BackendListResult>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendListResultToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendListResult &&
            (identical(other.path, path) || other.path == path) &&
            const DeepCollectionEquality().equals(other._entries, _entries) &&
            (identical(other.total, total) || other.total == total) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
      runtimeType, path, const DeepCollectionEquality().hash(_entries), total,
      truncated);

  @override
  String toString() {
    return 'BackendListResult(path: $path, entries: $entries, total: $total, truncated: $truncated)';
  }


}

/// @nodoc
abstract mixin class _$BackendListResultCopyWith<$Res>
    implements $BackendListResultCopyWith<$Res> {
  factory _$BackendListResultCopyWith(_BackendListResult value,
      $Res Function(_BackendListResult) _then) = __$BackendListResultCopyWithImpl;

  @override
  @useResult
  $Res call({
    String path, List<BackendListEntry> entries, int total, bool truncated
  });


}

/// @nodoc
class __$BackendListResultCopyWithImpl<$Res>
    implements _$BackendListResultCopyWith<$Res> {
  __$BackendListResultCopyWithImpl(this._self, this._then);

  final _BackendListResult _self;
  final $Res Function(_BackendListResult) _then;

  /// Create a copy of BackendListResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? path = null, Object? entries = null, Object? total = null, Object? truncated = null,}) {
    return _then(_BackendListResult(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      entries: null == entries
          ? _self._entries
          : entries // ignore: cast_nullable_to_non_nullable
      as List<BackendListEntry>,
      total: null == total
          ? _self.total
          : total // ignore: cast_nullable_to_non_nullable
      as int,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
    ));
  }


}


/// @nodoc
mixin _$BackendSearchMatch {

  String get path;

  int get line;

  int get column;

  String get preview;

  /// Create a copy of BackendSearchMatch
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendSearchMatchCopyWith<BackendSearchMatch> get copyWith =>
      _$BackendSearchMatchCopyWithImpl<BackendSearchMatch>(
          this as BackendSearchMatch, _$identity);

  /// Serializes this BackendSearchMatch to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendSearchMatch &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.line, line) || other.line == line) &&
            (identical(other.column, column) || other.column == column) &&
            (identical(other.preview, preview) || other.preview == preview));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, path, line, column, preview);

  @override
  String toString() {
    return 'BackendSearchMatch(path: $path, line: $line, column: $column, preview: $preview)';
  }


}

/// @nodoc
abstract mixin class $BackendSearchMatchCopyWith<$Res> {
  factory $BackendSearchMatchCopyWith(BackendSearchMatch value,
      $Res Function(BackendSearchMatch) _then) = _$BackendSearchMatchCopyWithImpl;

  @useResult
  $Res call({
    String path, int line, int column, String preview
  });


}

/// @nodoc
class _$BackendSearchMatchCopyWithImpl<$Res>
    implements $BackendSearchMatchCopyWith<$Res> {
  _$BackendSearchMatchCopyWithImpl(this._self, this._then);

  final BackendSearchMatch _self;
  final $Res Function(BackendSearchMatch) _then;

  /// Create a copy of BackendSearchMatch
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? path = null, Object? line = null, Object? column = null, Object? preview = null,}) {
    return _then(_self.copyWith(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      line: null == line
          ? _self.line
          : line // ignore: cast_nullable_to_non_nullable
      as int,
      column: null == column
          ? _self.column
          : column // ignore: cast_nullable_to_non_nullable
      as int,
      preview: null == preview
          ? _self.preview
          : preview // ignore: cast_nullable_to_non_nullable
      as String,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendSearchMatch].
extension BackendSearchMatchPatterns on BackendSearchMatch {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendSearchMatch value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendSearchMatch() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendSearchMatch value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendSearchMatch():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendSearchMatch value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendSearchMatch() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String path, int line, int column, String preview)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendSearchMatch() when $default != null:
  return $default(_that.path,_that.line,_that.column,_that.preview);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String path, int line, int column, String preview) $default,) {final _that = this;
  switch (_that) {
  case _BackendSearchMatch():
  return $default(_that.path,_that.line,_that.column,_that.preview);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String path, int line, int column, String preview)? $default,) {final _that = this;
  switch (_that) {
  case _BackendSearchMatch() when $default != null:
  return $default(_that.path,_that.line,_that.column,_that.preview);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendSearchMatch implements BackendSearchMatch {
  const _BackendSearchMatch(
      {required this.path, required this.line, required this.column, this.preview = ''});

  factory _BackendSearchMatch.fromJson(Map<String, dynamic> json) =>
      _$BackendSearchMatchFromJson(json);

  @override final String path;
  @override final int line;
  @override final int column;
  @override
  @JsonKey()
  final String preview;

  /// Create a copy of BackendSearchMatch
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendSearchMatchCopyWith<_BackendSearchMatch> get copyWith =>
      __$BackendSearchMatchCopyWithImpl<_BackendSearchMatch>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendSearchMatchToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendSearchMatch &&
            (identical(other.path, path) || other.path == path) &&
            (identical(other.line, line) || other.line == line) &&
            (identical(other.column, column) || other.column == column) &&
            (identical(other.preview, preview) || other.preview == preview));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(runtimeType, path, line, column, preview);

  @override
  String toString() {
    return 'BackendSearchMatch(path: $path, line: $line, column: $column, preview: $preview)';
  }


}

/// @nodoc
abstract mixin class _$BackendSearchMatchCopyWith<$Res>
    implements $BackendSearchMatchCopyWith<$Res> {
  factory _$BackendSearchMatchCopyWith(_BackendSearchMatch value,
      $Res Function(_BackendSearchMatch) _then) = __$BackendSearchMatchCopyWithImpl;

  @override
  @useResult
  $Res call({
    String path, int line, int column, String preview
  });


}

/// @nodoc
class __$BackendSearchMatchCopyWithImpl<$Res>
    implements _$BackendSearchMatchCopyWith<$Res> {
  __$BackendSearchMatchCopyWithImpl(this._self, this._then);

  final _BackendSearchMatch _self;
  final $Res Function(_BackendSearchMatch) _then;

  /// Create a copy of BackendSearchMatch
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? path = null, Object? line = null, Object? column = null, Object? preview = null,}) {
    return _then(_BackendSearchMatch(
      path: null == path
          ? _self.path
          : path // ignore: cast_nullable_to_non_nullable
      as String,
      line: null == line
          ? _self.line
          : line // ignore: cast_nullable_to_non_nullable
      as int,
      column: null == column
          ? _self.column
          : column // ignore: cast_nullable_to_non_nullable
      as int,
      preview: null == preview
          ? _self.preview
          : preview // ignore: cast_nullable_to_non_nullable
      as String,
    ));
  }


}


/// @nodoc
mixin _$BackendSearchResult {

  List<BackendSearchMatch> get matches;

  bool get truncated;

  int get count;

  /// Create a copy of BackendSearchResult
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendSearchResultCopyWith<BackendSearchResult> get copyWith =>
      _$BackendSearchResultCopyWithImpl<BackendSearchResult>(
          this as BackendSearchResult, _$identity);

  /// Serializes this BackendSearchResult to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendSearchResult &&
            const DeepCollectionEquality().equals(other.matches, matches) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated) &&
            (identical(other.count, count) || other.count == count));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
      runtimeType, const DeepCollectionEquality().hash(matches), truncated,
      count);

  @override
  String toString() {
    return 'BackendSearchResult(matches: $matches, truncated: $truncated, count: $count)';
  }


}

/// @nodoc
abstract mixin class $BackendSearchResultCopyWith<$Res> {
  factory $BackendSearchResultCopyWith(BackendSearchResult value,
      $Res Function(BackendSearchResult) _then) = _$BackendSearchResultCopyWithImpl;

  @useResult
  $Res call({
    List<BackendSearchMatch> matches, bool truncated, int count
  });


}

/// @nodoc
class _$BackendSearchResultCopyWithImpl<$Res>
    implements $BackendSearchResultCopyWith<$Res> {
  _$BackendSearchResultCopyWithImpl(this._self, this._then);

  final BackendSearchResult _self;
  final $Res Function(BackendSearchResult) _then;

  /// Create a copy of BackendSearchResult
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? matches = null, Object? truncated = null, Object? count = null,}) {
    return _then(_self.copyWith(
      matches: null == matches
          ? _self.matches
          : matches // ignore: cast_nullable_to_non_nullable
      as List<BackendSearchMatch>,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
      count: null == count
          ? _self.count
          : count // ignore: cast_nullable_to_non_nullable
      as int,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendSearchResult].
extension BackendSearchResultPatterns on BackendSearchResult {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendSearchResult value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendSearchResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendSearchResult value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendSearchResult():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendSearchResult value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendSearchResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<BackendSearchMatch> matches, bool truncated, int count)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendSearchResult() when $default != null:
  return $default(_that.matches,_that.truncated,_that.count);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<BackendSearchMatch> matches, bool truncated, int count) $default,) {final _that = this;
  switch (_that) {
  case _BackendSearchResult():
  return $default(_that.matches,_that.truncated,_that.count);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<BackendSearchMatch> matches, bool truncated, int count)? $default,) {final _that = this;
  switch (_that) {
  case _BackendSearchResult() when $default != null:
  return $default(_that.matches,_that.truncated,_that.count);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendSearchResult implements BackendSearchResult {
  const _BackendSearchResult(
      {final List<BackendSearchMatch> matches = const <BackendSearchMatch>[
      ], this.truncated = false, this.count = 0}) : _matches = matches;

  factory _BackendSearchResult.fromJson(Map<String, dynamic> json) =>
      _$BackendSearchResultFromJson(json);

  final List<BackendSearchMatch> _matches;

  @override
  @JsonKey()
  List<BackendSearchMatch> get matches {
    if (_matches is EqualUnmodifiableListView) return _matches;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_matches);
  }

  @override
  @JsonKey()
  final bool truncated;
  @override
  @JsonKey()
  final int count;

  /// Create a copy of BackendSearchResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendSearchResultCopyWith<_BackendSearchResult> get copyWith =>
      __$BackendSearchResultCopyWithImpl<_BackendSearchResult>(
          this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendSearchResultToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendSearchResult &&
            const DeepCollectionEquality().equals(other._matches, _matches) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated) &&
            (identical(other.count, count) || other.count == count));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
      runtimeType, const DeepCollectionEquality().hash(_matches), truncated,
      count);

  @override
  String toString() {
    return 'BackendSearchResult(matches: $matches, truncated: $truncated, count: $count)';
  }


}

/// @nodoc
abstract mixin class _$BackendSearchResultCopyWith<$Res>
    implements $BackendSearchResultCopyWith<$Res> {
  factory _$BackendSearchResultCopyWith(_BackendSearchResult value,
      $Res Function(_BackendSearchResult) _then) = __$BackendSearchResultCopyWithImpl;

  @override
  @useResult
  $Res call({
    List<BackendSearchMatch> matches, bool truncated, int count
  });


}

/// @nodoc
class __$BackendSearchResultCopyWithImpl<$Res>
    implements _$BackendSearchResultCopyWith<$Res> {
  __$BackendSearchResultCopyWithImpl(this._self, this._then);

  final _BackendSearchResult _self;
  final $Res Function(_BackendSearchResult) _then;

  /// Create a copy of BackendSearchResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? matches = null, Object? truncated = null, Object? count = null,}) {
    return _then(_BackendSearchResult(
      matches: null == matches
          ? _self._matches
          : matches // ignore: cast_nullable_to_non_nullable
      as List<BackendSearchMatch>,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
      count: null == count
          ? _self.count
          : count // ignore: cast_nullable_to_non_nullable
      as int,
    ));
  }


}


/// @nodoc
mixin _$BackendCommandResult {

  int? get exitCode;

  String get stdout;

  String get stderr;

  int get durationMs;

  bool get timedOut;

  bool get truncated;

  String get cwd;

  /// Create a copy of BackendCommandResult
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendCommandResultCopyWith<BackendCommandResult> get copyWith =>
      _$BackendCommandResultCopyWithImpl<BackendCommandResult>(
          this as BackendCommandResult, _$identity);

  /// Serializes this BackendCommandResult to a JSON map.
  Map<String, dynamic> toJson();


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendCommandResult &&
            (identical(other.exitCode, exitCode) ||
                other.exitCode == exitCode) &&
            (identical(other.stdout, stdout) || other.stdout == stdout) &&
            (identical(other.stderr, stderr) || other.stderr == stderr) &&
            (identical(other.durationMs, durationMs) ||
                other.durationMs == durationMs) &&
            (identical(other.timedOut, timedOut) ||
                other.timedOut == timedOut) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated) &&
            (identical(other.cwd, cwd) || other.cwd == cwd));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          exitCode,
          stdout,
          stderr,
          durationMs,
          timedOut,
          truncated,
          cwd);

  @override
  String toString() {
    return 'BackendCommandResult(exitCode: $exitCode, stdout: $stdout, stderr: $stderr, durationMs: $durationMs, timedOut: $timedOut, truncated: $truncated, cwd: $cwd)';
  }


}

/// @nodoc
abstract mixin class $BackendCommandResultCopyWith<$Res> {
  factory $BackendCommandResultCopyWith(BackendCommandResult value,
      $Res Function(BackendCommandResult) _then) = _$BackendCommandResultCopyWithImpl;

  @useResult
  $Res call({
    int? exitCode, String stdout, String stderr, int durationMs, bool timedOut, bool truncated, String cwd
  });


}

/// @nodoc
class _$BackendCommandResultCopyWithImpl<$Res>
    implements $BackendCommandResultCopyWith<$Res> {
  _$BackendCommandResultCopyWithImpl(this._self, this._then);

  final BackendCommandResult _self;
  final $Res Function(BackendCommandResult) _then;

  /// Create a copy of BackendCommandResult
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? exitCode = freezed, Object? stdout = null, Object? stderr = null, Object? durationMs = null, Object? timedOut = null, Object? truncated = null, Object? cwd = null,}) {
    return _then(_self.copyWith(
      exitCode: freezed == exitCode
          ? _self.exitCode
          : exitCode // ignore: cast_nullable_to_non_nullable
      as int?,
      stdout: null == stdout
          ? _self.stdout
          : stdout // ignore: cast_nullable_to_non_nullable
      as String,
      stderr: null == stderr
          ? _self.stderr
          : stderr // ignore: cast_nullable_to_non_nullable
      as String,
      durationMs: null == durationMs
          ? _self.durationMs
          : durationMs // ignore: cast_nullable_to_non_nullable
      as int,
      timedOut: null == timedOut
          ? _self.timedOut
          : timedOut // ignore: cast_nullable_to_non_nullable
      as bool,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
      cwd: null == cwd
          ? _self.cwd
          : cwd // ignore: cast_nullable_to_non_nullable
      as String,
    ));
  }

}


/// Adds pattern-matching-related methods to [BackendCommandResult].
extension BackendCommandResultPatterns on BackendCommandResult {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendCommandResult value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendCommandResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendCommandResult value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendCommandResult():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendCommandResult value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendCommandResult() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int? exitCode, String stdout, String stderr, int durationMs, bool timedOut, bool truncated, String cwd)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendCommandResult() when $default != null:
  return $default(_that.exitCode,_that.stdout,_that.stderr,_that.durationMs,_that.timedOut,_that.truncated,_that.cwd);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int? exitCode, String stdout, String stderr, int durationMs, bool timedOut, bool truncated, String cwd) $default,) {final _that = this;
  switch (_that) {
  case _BackendCommandResult():
  return $default(_that.exitCode,_that.stdout,_that.stderr,_that.durationMs,_that.timedOut,_that.truncated,_that.cwd);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int? exitCode, String stdout, String stderr, int durationMs, bool timedOut, bool truncated, String cwd)? $default,) {final _that = this;
  switch (_that) {
  case _BackendCommandResult() when $default != null:
  return $default(_that.exitCode,_that.stdout,_that.stderr,_that.durationMs,_that.timedOut,_that.truncated,_that.cwd);case _:
  return null;

  }
  }

}

/// @nodoc
@JsonSerializable()
class _BackendCommandResult implements BackendCommandResult {
  const _BackendCommandResult(
      {this.exitCode, this.stdout = '', this.stderr = '', this.durationMs = 0, this.timedOut = false, this.truncated = false, this.cwd = ''});

  factory _BackendCommandResult.fromJson(Map<String, dynamic> json) =>
      _$BackendCommandResultFromJson(json);

  @override final int? exitCode;
  @override
  @JsonKey()
  final String stdout;
  @override
  @JsonKey()
  final String stderr;
  @override
  @JsonKey()
  final int durationMs;
  @override
  @JsonKey()
  final bool timedOut;
  @override
  @JsonKey()
  final bool truncated;
  @override
  @JsonKey()
  final String cwd;

  /// Create a copy of BackendCommandResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendCommandResultCopyWith<_BackendCommandResult> get copyWith =>
      __$BackendCommandResultCopyWithImpl<_BackendCommandResult>(
          this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$BackendCommandResultToJson(this,);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendCommandResult &&
            (identical(other.exitCode, exitCode) ||
                other.exitCode == exitCode) &&
            (identical(other.stdout, stdout) || other.stdout == stdout) &&
            (identical(other.stderr, stderr) || other.stderr == stderr) &&
            (identical(other.durationMs, durationMs) ||
                other.durationMs == durationMs) &&
            (identical(other.timedOut, timedOut) ||
                other.timedOut == timedOut) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated) &&
            (identical(other.cwd, cwd) || other.cwd == cwd));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          exitCode,
          stdout,
          stderr,
          durationMs,
          timedOut,
          truncated,
          cwd);

  @override
  String toString() {
    return 'BackendCommandResult(exitCode: $exitCode, stdout: $stdout, stderr: $stderr, durationMs: $durationMs, timedOut: $timedOut, truncated: $truncated, cwd: $cwd)';
  }


}

/// @nodoc
abstract mixin class _$BackendCommandResultCopyWith<$Res>
    implements $BackendCommandResultCopyWith<$Res> {
  factory _$BackendCommandResultCopyWith(_BackendCommandResult value,
      $Res Function(_BackendCommandResult) _then) = __$BackendCommandResultCopyWithImpl;

  @override
  @useResult
  $Res call({
    int? exitCode, String stdout, String stderr, int durationMs, bool timedOut, bool truncated, String cwd
  });


}

/// @nodoc
class __$BackendCommandResultCopyWithImpl<$Res>
    implements _$BackendCommandResultCopyWith<$Res> {
  __$BackendCommandResultCopyWithImpl(this._self, this._then);

  final _BackendCommandResult _self;
  final $Res Function(_BackendCommandResult) _then;

  /// Create a copy of BackendCommandResult
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? exitCode = freezed, Object? stdout = null, Object? stderr = null, Object? durationMs = null, Object? timedOut = null, Object? truncated = null, Object? cwd = null,}) {
    return _then(_BackendCommandResult(
      exitCode: freezed == exitCode
          ? _self.exitCode
          : exitCode // ignore: cast_nullable_to_non_nullable
      as int?,
      stdout: null == stdout
          ? _self.stdout
          : stdout // ignore: cast_nullable_to_non_nullable
      as String,
      stderr: null == stderr
          ? _self.stderr
          : stderr // ignore: cast_nullable_to_non_nullable
      as String,
      durationMs: null == durationMs
          ? _self.durationMs
          : durationMs // ignore: cast_nullable_to_non_nullable
      as int,
      timedOut: null == timedOut
          ? _self.timedOut
          : timedOut // ignore: cast_nullable_to_non_nullable
      as bool,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
      cwd: null == cwd
          ? _self.cwd
          : cwd // ignore: cast_nullable_to_non_nullable
      as String,
    ));
  }


}

/// @nodoc
mixin _$BackendStatus {

  BackendPhase get phase;

  RustBackendInfo? get info;

  String? get executable;

  String? get error;

  /// Create a copy of BackendStatus
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $BackendStatusCopyWith<BackendStatus> get copyWith =>
      _$BackendStatusCopyWithImpl<BackendStatus>(
          this as BackendStatus, _$identity);


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is BackendStatus &&
            (identical(other.phase, phase) || other.phase == phase) &&
            (identical(other.info, info) || other.info == info) &&
            (identical(other.executable, executable) ||
                other.executable == executable) &&
            (identical(other.error, error) || other.error == error));
  }


  @override
  int get hashCode => Object.hash(runtimeType, phase, info, executable, error);

  @override
  String toString() {
    return 'BackendStatus(phase: $phase, info: $info, executable: $executable, error: $error)';
  }


}

/// @nodoc
abstract mixin class $BackendStatusCopyWith<$Res> {
  factory $BackendStatusCopyWith(BackendStatus value,
      $Res Function(BackendStatus) _then) = _$BackendStatusCopyWithImpl;

  @useResult
  $Res call({
    BackendPhase phase, RustBackendInfo? info, String? executable, String? error
  });


  $RustBackendInfoCopyWith<$Res>? get info;

}

/// @nodoc
class _$BackendStatusCopyWithImpl<$Res>
    implements $BackendStatusCopyWith<$Res> {
  _$BackendStatusCopyWithImpl(this._self, this._then);

  final BackendStatus _self;
  final $Res Function(BackendStatus) _then;

  /// Create a copy of BackendStatus
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? phase = null, Object? info = freezed, Object? executable = freezed, Object? error = freezed,}) {
    return _then(_self.copyWith(
      phase: null == phase
          ? _self.phase
          : phase // ignore: cast_nullable_to_non_nullable
      as BackendPhase,
      info: freezed == info
          ? _self.info
          : info // ignore: cast_nullable_to_non_nullable
      as RustBackendInfo?,
      executable: freezed == executable
          ? _self.executable
          : executable // ignore: cast_nullable_to_non_nullable
      as String?,
      error: freezed == error
          ? _self.error
          : error // ignore: cast_nullable_to_non_nullable
      as String?,
    ));
  }

  /// Create a copy of BackendStatus
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $RustBackendInfoCopyWith<$Res>? get info {
    if (_self.info == null) {
      return null;
    }

    return $RustBackendInfoCopyWith<$Res>(_self.info!, (value) {
      return _then(_self.copyWith(info: value));
    });
  }
}


/// Adds pattern-matching-related methods to [BackendStatus].
extension BackendStatusPatterns on BackendStatus {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _BackendStatus value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _BackendStatus() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BackendStatus value) $default,){
  final _that = this;
  switch (_that) {
  case _BackendStatus():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BackendStatus value)? $default,){
  final _that = this;
  switch (_that) {
  case _BackendStatus() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( BackendPhase phase, RustBackendInfo? info, String? executable, String? error)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _BackendStatus() when $default != null:
  return $default(_that.phase,_that.info,_that.executable,_that.error);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( BackendPhase phase, RustBackendInfo? info, String? executable, String? error) $default,) {final _that = this;
  switch (_that) {
  case _BackendStatus():
  return $default(_that.phase,_that.info,_that.executable,_that.error);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( BackendPhase phase, RustBackendInfo? info, String? executable, String? error)? $default,) {final _that = this;
  switch (_that) {
  case _BackendStatus() when $default != null:
  return $default(_that.phase,_that.info,_that.executable,_that.error);case _:
  return null;

  }
  }

}

/// @nodoc


class _BackendStatus extends BackendStatus {
  const _BackendStatus({this.phase = BackendPhase
      .stopped, this.info, this.executable, this.error}) : super._();


  @override
  @JsonKey()
  final BackendPhase phase;
  @override final RustBackendInfo? info;
  @override final String? executable;
  @override final String? error;

  /// Create a copy of BackendStatus
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$BackendStatusCopyWith<_BackendStatus> get copyWith =>
      __$BackendStatusCopyWithImpl<_BackendStatus>(this, _$identity);


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _BackendStatus &&
            (identical(other.phase, phase) || other.phase == phase) &&
            (identical(other.info, info) || other.info == info) &&
            (identical(other.executable, executable) ||
                other.executable == executable) &&
            (identical(other.error, error) || other.error == error));
  }


  @override
  int get hashCode => Object.hash(runtimeType, phase, info, executable, error);

  @override
  String toString() {
    return 'BackendStatus(phase: $phase, info: $info, executable: $executable, error: $error)';
  }


}

/// @nodoc
abstract mixin class _$BackendStatusCopyWith<$Res>
    implements $BackendStatusCopyWith<$Res> {
  factory _$BackendStatusCopyWith(_BackendStatus value,
      $Res Function(_BackendStatus) _then) = __$BackendStatusCopyWithImpl;

  @override
  @useResult
  $Res call({
    BackendPhase phase, RustBackendInfo? info, String? executable, String? error
  });


  @override $RustBackendInfoCopyWith<$Res>? get info;

}

/// @nodoc
class __$BackendStatusCopyWithImpl<$Res>
    implements _$BackendStatusCopyWith<$Res> {
  __$BackendStatusCopyWithImpl(this._self, this._then);

  final _BackendStatus _self;
  final $Res Function(_BackendStatus) _then;

  /// Create a copy of BackendStatus
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? phase = null, Object? info = freezed, Object? executable = freezed, Object? error = freezed,}) {
    return _then(_BackendStatus(
      phase: null == phase
          ? _self.phase
          : phase // ignore: cast_nullable_to_non_nullable
      as BackendPhase,
      info: freezed == info
          ? _self.info
          : info // ignore: cast_nullable_to_non_nullable
      as RustBackendInfo?,
      executable: freezed == executable
          ? _self.executable
          : executable // ignore: cast_nullable_to_non_nullable
      as String?,
      error: freezed == error
          ? _self.error
          : error // ignore: cast_nullable_to_non_nullable
      as String?,
    ));
  }

  /// Create a copy of BackendStatus
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $RustBackendInfoCopyWith<$Res>? get info {
    if (_self.info == null) {
      return null;
    }

    return $RustBackendInfoCopyWith<$Res>(_self.info!, (value) {
      return _then(_self.copyWith(info: value));
    });
  }
}

/// @nodoc
mixin _$WorkspaceSearchState {

  String get query;

  List<BackendSearchMatch> get matches;

  bool get loading;

  bool get truncated;

  bool get searched;

  String? get error;

  /// Create a copy of WorkspaceSearchState
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $WorkspaceSearchStateCopyWith<WorkspaceSearchState> get copyWith =>
      _$WorkspaceSearchStateCopyWithImpl<WorkspaceSearchState>(
          this as WorkspaceSearchState, _$identity);


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is WorkspaceSearchState &&
            (identical(other.query, query) || other.query == query) &&
            const DeepCollectionEquality().equals(other.matches, matches) &&
            (identical(other.loading, loading) || other.loading == loading) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated) &&
            (identical(other.searched, searched) ||
                other.searched == searched) &&
            (identical(other.error, error) || other.error == error));
  }


  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          query,
          const DeepCollectionEquality().hash(matches),
          loading,
          truncated,
          searched,
          error);

  @override
  String toString() {
    return 'WorkspaceSearchState(query: $query, matches: $matches, loading: $loading, truncated: $truncated, searched: $searched, error: $error)';
  }


}

/// @nodoc
abstract mixin class $WorkspaceSearchStateCopyWith<$Res> {
  factory $WorkspaceSearchStateCopyWith(WorkspaceSearchState value,
      $Res Function(WorkspaceSearchState) _then) = _$WorkspaceSearchStateCopyWithImpl;

  @useResult
  $Res call({
    String query, List<
        BackendSearchMatch> matches, bool loading, bool truncated, bool searched, String? error
  });


}

/// @nodoc
class _$WorkspaceSearchStateCopyWithImpl<$Res>
    implements $WorkspaceSearchStateCopyWith<$Res> {
  _$WorkspaceSearchStateCopyWithImpl(this._self, this._then);

  final WorkspaceSearchState _self;
  final $Res Function(WorkspaceSearchState) _then;

  /// Create a copy of WorkspaceSearchState
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call(
      {Object? query = null, Object? matches = null, Object? loading = null, Object? truncated = null, Object? searched = null, Object? error = freezed,}) {
    return _then(_self.copyWith(
      query: null == query
          ? _self.query
          : query // ignore: cast_nullable_to_non_nullable
      as String,
      matches: null == matches
          ? _self.matches
          : matches // ignore: cast_nullable_to_non_nullable
      as List<BackendSearchMatch>,
      loading: null == loading
          ? _self.loading
          : loading // ignore: cast_nullable_to_non_nullable
      as bool,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
      searched: null == searched
          ? _self.searched
          : searched // ignore: cast_nullable_to_non_nullable
      as bool,
      error: freezed == error
          ? _self.error
          : error // ignore: cast_nullable_to_non_nullable
      as String?,
    ));
  }

}


/// Adds pattern-matching-related methods to [WorkspaceSearchState].
extension WorkspaceSearchStatePatterns on WorkspaceSearchState {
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

  @optionalTypeArgs TResult maybeMap

  <

  TResult

  extends

  Object?

  >

  (

  TResult Function( _WorkspaceSearchState value)? $default,{required TResult orElse(),}){
  final _that = this;
  switch (_that) {
  case _WorkspaceSearchState() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _WorkspaceSearchState value) $default,){
  final _that = this;
  switch (_that) {
  case _WorkspaceSearchState():
  return $default(_that);case _:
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

  @optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _WorkspaceSearchState value)? $default,){
  final _that = this;
  switch (_that) {
  case _WorkspaceSearchState() when $default != null:
  return $default(_that);case _:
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

  @optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String query, List<BackendSearchMatch> matches, bool loading, bool truncated, bool searched, String? error)? $default,{required TResult orElse(),}) {final _that = this;
  switch (_that) {
  case _WorkspaceSearchState() when $default != null:
  return $default(_that.query,_that.matches,_that.loading,_that.truncated,_that.searched,_that.error);case _:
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

  @optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String query, List<BackendSearchMatch> matches, bool loading, bool truncated, bool searched, String? error) $default,) {final _that = this;
  switch (_that) {
  case _WorkspaceSearchState():
  return $default(_that.query,_that.matches,_that.loading,_that.truncated,_that.searched,_that.error);case _:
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

  @optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String query, List<BackendSearchMatch> matches, bool loading, bool truncated, bool searched, String? error)? $default,) {final _that = this;
  switch (_that) {
  case _WorkspaceSearchState() when $default != null:
  return $default(_that.query,_that.matches,_that.loading,_that.truncated,_that.searched,_that.error);case _:
  return null;

  }
  }

}

/// @nodoc


class _WorkspaceSearchState implements WorkspaceSearchState {
  const _WorkspaceSearchState(
      {this.query = '', final List<BackendSearchMatch> matches = const <
          BackendSearchMatch>[
      ], this.loading = false, this.truncated = false, this.searched = false, this.error})
      : _matches = matches;


  @override
  @JsonKey()
  final String query;
  final List<BackendSearchMatch> _matches;

  @override
  @JsonKey()
  List<BackendSearchMatch> get matches {
    if (_matches is EqualUnmodifiableListView) return _matches;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_matches);
  }

  @override
  @JsonKey()
  final bool loading;
  @override
  @JsonKey()
  final bool truncated;
  @override
  @JsonKey()
  final bool searched;
  @override final String? error;

  /// Create a copy of WorkspaceSearchState
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$WorkspaceSearchStateCopyWith<_WorkspaceSearchState> get copyWith =>
      __$WorkspaceSearchStateCopyWithImpl<_WorkspaceSearchState>(
          this, _$identity);


  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType && other is _WorkspaceSearchState &&
            (identical(other.query, query) || other.query == query) &&
            const DeepCollectionEquality().equals(other._matches, _matches) &&
            (identical(other.loading, loading) || other.loading == loading) &&
            (identical(other.truncated, truncated) ||
                other.truncated == truncated) &&
            (identical(other.searched, searched) ||
                other.searched == searched) &&
            (identical(other.error, error) || other.error == error));
  }


  @override
  int get hashCode =>
      Object.hash(
          runtimeType,
          query,
          const DeepCollectionEquality().hash(_matches),
          loading,
          truncated,
          searched,
          error);

  @override
  String toString() {
    return 'WorkspaceSearchState(query: $query, matches: $matches, loading: $loading, truncated: $truncated, searched: $searched, error: $error)';
  }


}

/// @nodoc
abstract mixin class _$WorkspaceSearchStateCopyWith<$Res>
    implements $WorkspaceSearchStateCopyWith<$Res> {
  factory _$WorkspaceSearchStateCopyWith(_WorkspaceSearchState value,
      $Res Function(_WorkspaceSearchState) _then) = __$WorkspaceSearchStateCopyWithImpl;

  @override
  @useResult
  $Res call({
    String query, List<
        BackendSearchMatch> matches, bool loading, bool truncated, bool searched, String? error
  });


}

/// @nodoc
class __$WorkspaceSearchStateCopyWithImpl<$Res>
    implements _$WorkspaceSearchStateCopyWith<$Res> {
  __$WorkspaceSearchStateCopyWithImpl(this._self, this._then);

  final _WorkspaceSearchState _self;
  final $Res Function(_WorkspaceSearchState) _then;

  /// Create a copy of WorkspaceSearchState
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call(
      {Object? query = null, Object? matches = null, Object? loading = null, Object? truncated = null, Object? searched = null, Object? error = freezed,}) {
    return _then(_WorkspaceSearchState(
      query: null == query
          ? _self.query
          : query // ignore: cast_nullable_to_non_nullable
      as String,
      matches: null == matches
          ? _self._matches
          : matches // ignore: cast_nullable_to_non_nullable
      as List<BackendSearchMatch>,
      loading: null == loading
          ? _self.loading
          : loading // ignore: cast_nullable_to_non_nullable
      as bool,
      truncated: null == truncated
          ? _self.truncated
          : truncated // ignore: cast_nullable_to_non_nullable
      as bool,
      searched: null == searched
          ? _self.searched
          : searched // ignore: cast_nullable_to_non_nullable
      as bool,
      error: freezed == error
          ? _self.error
          : error // ignore: cast_nullable_to_non_nullable
      as String?,
    ));
  }


}

// dart format on
