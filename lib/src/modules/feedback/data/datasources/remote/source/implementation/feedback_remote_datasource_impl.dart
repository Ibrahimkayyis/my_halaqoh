import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:logger/logger.dart';
import '../../../../../domain/models/feedback_model.dart';
import '../../mapper/feedback_mapper.dart';
import '../abstract/feedback_remote_datasource.dart';

/// Implementation of [FeedbackRemoteDataSource] using Cloud Firestore
/// and Firebase Storage.
class FeedbackRemoteDataSourceImpl implements FeedbackRemoteDataSource {
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final Logger _logger = Logger();

  FeedbackRemoteDataSourceImpl(this._firestore, [FirebaseStorage? storage])
      : _storage = storage ?? FirebaseStorage.instance;

  @override
  Future<String> submitFeedback(FeedbackModel feedback) async {
    try {
      final docRef = _firestore.collection('feedback').doc();
      final data = FeedbackMapper.toFirestore(feedback);
      await docRef.set(data);
      return docRef.id;
    } catch (e, stack) {
      _logger.e('Error submitting feedback to Firestore', error: e, stackTrace: stack);
      rethrow;
    }
  }

  @override
  Future<String> uploadAttachment({
    required String feedbackId,
    required String filePath,
    required int index,
  }) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) {
        throw StateError('User must be authenticated to upload attachments.');
      }

      final file = File(filePath);
      final rawExt = filePath.split('.').last.toLowerCase();
      final String ext;
      final String mimeType;
      switch (rawExt) {
        case 'png':
          ext = 'png';
          mimeType = 'image/png';
          break;
        case 'webp':
          ext = 'webp';
          mimeType = 'image/webp';
          break;
        case 'jpg':
        case 'jpeg':
          ext = rawExt;
          mimeType = 'image/jpeg';
          break;
        default:
          throw ArgumentError('Format gambar tidak didukung: .$rawExt');
      }

      final fileName = 'attachment_${index}_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final ref = _storage
          .ref()
          .child('feedback_attachments')
          .child(uid)
          .child(feedbackId)
          .child(fileName);

      final uploadTask = await ref.putFile(
        file,
        SettableMetadata(contentType: mimeType),
      );

      return await uploadTask.ref.getDownloadURL();
    } catch (e, stack) {
      _logger.e('Error uploading feedback attachment to Firebase Storage',
          error: e, stackTrace: stack);
      rethrow;
    }
  }

  @override
  Future<List<FeedbackModel>> getFeedbackByUserId(String userId) async {
    try {
      final snapshot = await _firestore
          .collection('feedback')
          .where('userId', isEqualTo: userId)
          .get();

      final list = snapshot.docs.map(FeedbackMapper.fromFirestore).toList();
      list.sort((a, b) {
        final aDate = a.createdAt ?? DateTime(2000);
        final bDate = b.createdAt ?? DateTime(2000);
        return bDate.compareTo(aDate);
      });
      return list;
    } catch (e, stack) {
      _logger.e('Error getting user feedback', error: e, stackTrace: stack);
      rethrow;
    }
  }
}
