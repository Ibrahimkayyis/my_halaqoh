// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'badal_session_cubit.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$BadalSessionState {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BadalSessionState);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BadalSessionState()';
}


}

/// @nodoc
class $BadalSessionStateCopyWith<$Res>  {
$BadalSessionStateCopyWith(BadalSessionState _, $Res Function(BadalSessionState) __);
}


/// Adds pattern-matching-related methods to [BadalSessionState].
extension BadalSessionStatePatterns on BadalSessionState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( _Idle value)?  idle,TResult Function( _Active value)?  active,required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Idle() when idle != null:
return idle(_that);case _Active() when active != null:
return active(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( _Idle value)  idle,required TResult Function( _Active value)  active,}){
final _that = this;
switch (_that) {
case _Idle():
return idle(_that);case _Active():
return active(_that);case _:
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( _Idle value)?  idle,TResult? Function( _Active value)?  active,}){
final _that = this;
switch (_that) {
case _Idle() when idle != null:
return idle(_that);case _Active() when active != null:
return active(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  idle,TResult Function( GuruModel targetGuru,  HalaqohModel? targetHalaqoh)?  active,required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Idle() when idle != null:
return idle();case _Active() when active != null:
return active(_that.targetGuru,_that.targetHalaqoh);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  idle,required TResult Function( GuruModel targetGuru,  HalaqohModel? targetHalaqoh)  active,}) {final _that = this;
switch (_that) {
case _Idle():
return idle();case _Active():
return active(_that.targetGuru,_that.targetHalaqoh);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  idle,TResult? Function( GuruModel targetGuru,  HalaqohModel? targetHalaqoh)?  active,}) {final _that = this;
switch (_that) {
case _Idle() when idle != null:
return idle();case _Active() when active != null:
return active(_that.targetGuru,_that.targetHalaqoh);case _:
  return null;

}
}

}

/// @nodoc


class _Idle implements BadalSessionState {
  const _Idle();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _Idle);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BadalSessionState.idle()';
}


}




/// @nodoc


class _Active implements BadalSessionState {
  const _Active({required this.targetGuru, required this.targetHalaqoh});
  

 final  GuruModel targetGuru;
 final  HalaqohModel? targetHalaqoh;

/// Create a copy of BadalSessionState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ActiveCopyWith<_Active> get copyWith => __$ActiveCopyWithImpl<_Active>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _Active&&(identical(other.targetGuru, targetGuru) || other.targetGuru == targetGuru)&&(identical(other.targetHalaqoh, targetHalaqoh) || other.targetHalaqoh == targetHalaqoh));
}


@override
int get hashCode => Object.hash(runtimeType,targetGuru,targetHalaqoh);

@override
String toString() {
  return 'BadalSessionState.active(targetGuru: $targetGuru, targetHalaqoh: $targetHalaqoh)';
}


}

/// @nodoc
abstract mixin class _$ActiveCopyWith<$Res> implements $BadalSessionStateCopyWith<$Res> {
  factory _$ActiveCopyWith(_Active value, $Res Function(_Active) _then) = __$ActiveCopyWithImpl;
@useResult
$Res call({
 GuruModel targetGuru, HalaqohModel? targetHalaqoh
});


$GuruModelCopyWith<$Res> get targetGuru;$HalaqohModelCopyWith<$Res>? get targetHalaqoh;

}
/// @nodoc
class __$ActiveCopyWithImpl<$Res>
    implements _$ActiveCopyWith<$Res> {
  __$ActiveCopyWithImpl(this._self, this._then);

  final _Active _self;
  final $Res Function(_Active) _then;

/// Create a copy of BadalSessionState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? targetGuru = null,Object? targetHalaqoh = freezed,}) {
  return _then(_Active(
targetGuru: null == targetGuru ? _self.targetGuru : targetGuru // ignore: cast_nullable_to_non_nullable
as GuruModel,targetHalaqoh: freezed == targetHalaqoh ? _self.targetHalaqoh : targetHalaqoh // ignore: cast_nullable_to_non_nullable
as HalaqohModel?,
  ));
}

/// Create a copy of BadalSessionState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$GuruModelCopyWith<$Res> get targetGuru {
  
  return $GuruModelCopyWith<$Res>(_self.targetGuru, (value) {
    return _then(_self.copyWith(targetGuru: value));
  });
}/// Create a copy of BadalSessionState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$HalaqohModelCopyWith<$Res>? get targetHalaqoh {
    if (_self.targetHalaqoh == null) {
    return null;
  }

  return $HalaqohModelCopyWith<$Res>(_self.targetHalaqoh!, (value) {
    return _then(_self.copyWith(targetHalaqoh: value));
  });
}
}

// dart format on
