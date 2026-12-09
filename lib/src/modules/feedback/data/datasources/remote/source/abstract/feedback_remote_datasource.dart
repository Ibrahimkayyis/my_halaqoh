import '../../../../../domain/models/feedback_model.dart';

/// Abstract interface for Feedback Remote Data Source.
abstract class FeedbackRemoteDataSource {
  /// Saves the feedback document to Firestore `/feedback/{autoId}`.
  /// Returns the newly generated document ID.
  Future<String> submitFeedback(FeedbackModel feedback);

  /// Uploads an image file to Firebase Storage under `feedback_attachments/{userId}/{feedbackId}/`
  /// and returns the download URL.
  Future<String> uploadAttachment({
    required String feedbackId,
    required String filePath,
    required int index,
  });

  /// Fetches feedbacks submitted by a specific user.
  Future<List<FeedbackModel>> getFeedbackByUserId(String userId);
}
