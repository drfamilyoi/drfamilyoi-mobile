/// Application messages from SRS Report 3 §5.3.
/// Codes map 1-to-1 with the functional-requirements message table.
///
/// Template placeholders use Dart string-interpolation conventions:
///   •  messages → plain const String String String
///   • Dynamic messages →  method returning String
  // ---------------------------------------------------------------------------
  // AUTH — Authentication & Account
  // ---------------------------------------------------------------------------
   const String auth001 = 'Đăng ký thành công! Vui lòng xác thực OTP để kích hoạt tài khoản.';
   const String auth002 = 'Email hoặc số điện thoại này đã được sử dụng để đăng ký.';
   const String auth003 = 'Mật khẩu phải có ít nhất 8 ký tự, bao gồm chữ và số.';
   const String auth004 = 'Số điện thoại hoặc mật khẩu không đúng.';
   const String auth005 = 'Xác thực OTP thành công.';
   const String auth006 = 'Mã OTP không chính xác. Vui lòng thử lại.';
   const String auth007 = 'Mã OTP đã hết hạn. Vui lòng yêu cầu mã mới.';
   const String auth008 = 'Mã OTP mới đã được gửi đến email/số điện thoại của bạn.';
   const String auth009 = 'Đăng nhập thành công.';
   const String auth010 = 'Email/số điện thoại hoặc mật khẩu không chính xác.';
   const String auth011 = 'Tài khoản của bạn đã bị khóa. Vui lòng liên hệ bộ phận hỗ trợ.';
   const String auth012 = 'Tài khoản của bạn đang chờ Quản trị viên phê duyệt hồ sơ hành nghề.';
   const String auth013 = 'Tài khoản của bạn đã bị tạm ngưng do vi phạm chính sách. Vui lòng liên hệ hỗ trợ.';
   const String auth014 = 'Đăng nhập bằng Google thành công.';
   const String auth015 = 'Không thể xác thực với Google/Zalo. Vui lòng thử lại.';
   const String auth016 = 'Bạn có chắc chắn muốn đăng xuất khỏi thiết bị này?';
   const String auth017 = 'Bạn đã đăng xuất thành công.';
   const String auth018 = 'Mật khẩu của bạn đã được đặt lại thành công.';
   const String auth019 = 'Mật khẩu mới không được trùng với mật khẩu hiện tại.';
   const String auth020 = 'Bạn cần đồng ý với Chính sách bảo mật và Điều khoản sử dụng để tiếp tục.';
   const String auth021 = 'Vui lòng đọc và đồng ý với Chính sách bảo mật trước khi sử dụng tính năng này.';
   const String auth022 = 'Chứng chỉ hành nghề đã được tải lên và đang chờ xét duyệt.';
   const String auth023 = 'Định dạng tệp không được hỗ trợ. Vui lòng tải lên tệp PDF, JPG hoặc PNG.';
   const String auth024 = 'Bạn có chắc chắn muốn xóa tài khoản? Yêu cầu sẽ được xử lý sau 30 ngày và có thể hủy trong thời gian này.';
   const String auth025 = 'Yêu cầu xóa tài khoản của bạn đã được ghi nhận và sẽ được xử lý sau 30 ngày.';
   const String auth026 = 'Yêu cầu xóa tài khoản đã được hủy thành công.';
   const String auth027 = 'Yêu cầu xuất dữ liệu cá nhân đã được gửi. Bạn sẽ nhận được tệp dữ liệu qua email trong vòng 48 giờ.';

  // ---------------------------------------------------------------------------
  // FAM — Family group management
  // ---------------------------------------------------------------------------
   const String fam001 = 'Thông tin cá nhân đã được cập nhật.';
   const String fam002 = 'Nhóm gia đình đã được tạo thành công.';
   const String fam003 = 'Mã QR mời đã được tạo. Mã có hiệu lực trong 24 giờ.';
   const String fam004 = 'Bạn đã tham gia nhóm gia đình thành công.';
   const String fam005 = 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
   const String fam006 = 'Lời mời này đã bị người quản lý nhóm thu hồi.';
   const String fam007 = 'Bạn có chắc chắn muốn rời khỏi nhóm gia đình này?';
   const String fam008 = 'Bạn đã rời khỏi nhóm gia đình.';
   String fam009(String memberName) => '$memberName đã rời khỏi nhóm gia đình của bạn.';
   const String fam010 = 'Bạn có chắc chắn muốn giải tán nhóm gia đình? Tất cả thành viên sẽ bị xóa khỏi nhóm.';
   const String fam011 = 'Nhóm gia đình đã được giải tán.';
   const String fam012 = 'Lời mời đã được thu hồi.';

  // ---------------------------------------------------------------------------
  // PRF — Profile & Health record
  // ---------------------------------------------------------------------------
   const String prf001 = 'Bạn đã là thành viên của một nhóm gia đình khác.';
   const String prf002 = 'Hồ sơ sức khỏe đã được cập nhật.';
   const String prf003 = 'Vui lòng điền đầy đủ các trường bắt buộc.';
   const String prf004 = 'Dữ liệu ngoại tuyến đã được đồng bộ thành công.';
   const String prf005 = 'Một số dữ liệu chưa được đồng bộ. Dữ liệu sẽ tự động đồng bộ khi có kết nối mạng.';

  // ---------------------------------------------------------------------------
  // MED — Medication schedule & tracking
  // ---------------------------------------------------------------------------
   const String med001 = 'Đồng bộ dữ liệu thất bại. Vui lòng kiểm tra kết nối mạng và thử lại.';
   const String med002 = 'Lịch uống thuốc đã được thêm thành công.';
   const String med003 = 'Vui lòng nhập đầy đủ tên thuốc, liều lượng, thời gian và thời hạn sử dụng.';
   const String med004 = 'Lịch uống thuốc đã được cập nhật.';
   const String med005 = 'Bạn có chắc chắn muốn xóa lịch uống thuốc này? Các nhắc nhở liên quan sẽ bị hủy.';
   const String med006 = 'Lịch uống thuốc đã được xóa.';
   const String med007 = 'Đã ghi nhận bạn uống thuốc đúng giờ.';
   const String med008 = 'Bạn đã bỏ lỡ một liều thuốc theo lịch trình.';
   String med009(String memberName) => '$memberName chưa xác nhận uống thuốc theo lịch trong 30 phút qua.';
   String med010(String drugName) => 'Thuốc $drugName của bạn sắp hết. Hãy chuẩn bị mua thêm.';
   const String med011 = 'Đã nhận diện đơn thuốc. Vui lòng kiểm tra và xác nhận thông tin trước khi lưu.';
   const String med012 = 'Không thể nhận diện đơn thuốc từ hình ảnh. Vui lòng thử chụp lại hoặc nhập thủ công.';
   const String med013 = 'Chỉ số sức khỏe đã được ghi nhận.';
   const String med014 = 'Chỉ số huyết áp/đường huyết của bạn nằm ngoài mức bình thường. Hãy theo dõi và tham khảo ý kiến dược sĩ nếu cần.';

  // ---------------------------------------------------------------------------
  // AI — AI assistant
  // ---------------------------------------------------------------------------
   const String ai001 = '[Nội dung mẹo sức khỏe hôm nay]'; // dynamic placeholder
   String ai002(String drugName) => 'Cảnh báo: Thuốc bạn vừa thêm có thể tương tác nguy hiểm với $drugName. Vui lòng tham khảo ý kiến dược sĩ trước khi sử dụng.';
   const String ai003 = 'Không phát hiện tương tác nguy hiểm giữa các thuốc hiện tại.';
   const String ai004 = 'Trợ lý AI không thể đưa ra chẩn đoán y khoa. Vui lòng đặt lịch tư vấn với dược sĩ để được hỗ trợ chính xác hơn.';
   const String ai005 = 'Trợ lý AI hiện không thể xử lý yêu cầu của bạn. Vui lòng thử lại sau.';
   const String ai006 = 'Cảm ơn bạn đã đánh giá câu trả lời.';
   const String ai007 = 'Đã tạo nhắc nhở uống thuốc theo yêu cầu của bạn.';

  // ---------------------------------------------------------------------------
  // NOTI — Notifications
  // ---------------------------------------------------------------------------
   const String noti001 = 'Trợ lý AI đề xuất thay đổi sau: [nội dung]. Bạn có xác nhận không?'; // dynamic
   const String noti002 = 'Tùy chọn thông báo đã được lưu.';
   String noti003(String drugName, String dosage) => 'Đã đến giờ uống $drugName — liều lượng $dosage.';
   const String noti004 = '[Nội dung khuyến mãi]'; // dynamic placeholder

  // ---------------------------------------------------------------------------
  // CONS — Consultation
  // ---------------------------------------------------------------------------
   const String cons001 = '[Nội dung thông báo từ quản trị viên]'; // dynamic placeholder
   String cons002(String fee) => 'Phí tư vấn với dược sĩ này là $fee VNĐ.';
   const String cons003 = 'Yêu cầu tư vấn đã được gửi. Vui lòng chờ dược sĩ phản hồi.';
   const String cons004 = 'Số dư ví của bạn không đủ để thực hiện yêu cầu tư vấn. Vui lòng nạp thêm tiền.';
   String cons005(String pharmacistName) => 'Dược sĩ $pharmacistName đã chấp nhận yêu cầu tư vấn của bạn.';
   const String cons006 = 'Yêu cầu tư vấn của bạn đã bị từ chối. Vui lòng chọn dược sĩ khác.';
   const String cons007 = 'Bạn có chắc chắn muốn kết thúc phiên tư vấn này?';
   const String cons008 = 'Phiên tư vấn đã kết thúc.';
   const String cons009 = 'Dược sĩ hiện không trực tuyến. Vui lòng chọn dược sĩ khác hoặc thử lại sau.';
   const String cons010 = 'Tệp/hình ảnh đã được gửi.';
   const String cons011 = 'Không thể gửi tệp. Vui lòng kiểm tra kết nối mạng và thử lại.';
   const String cons012 = 'Đang kết nối cuộc gọi...';
   const String cons013 = 'Không thể kết nối cuộc gọi. Vui lòng kiểm tra kết nối mạng.';
   const String cons014 = 'Kết nối mạng không ổn định. Chất lượng cuộc gọi có thể bị ảnh hưởng.';
   const String cons015 = 'Ghi chú tư vấn đã được lưu.';
   const String cons016 = 'Cảm ơn bạn đã đánh giá phiên tư vấn.';

  // ---------------------------------------------------------------------------
  // PAY — Payment & Wallet
  // ---------------------------------------------------------------------------
   const String pay001 = 'Bạn chỉ có thể đánh giá sau khi phiên tư vấn đã kết thúc.';
   String pay002(String amount) => 'Nạp $amount VNĐ vào ví thành công.';
   const String pay003 = 'Giao dịch nạp tiền không thành công. Vui lòng thử lại.';
   String pay004(String amount, String account) => 'Bạn có chắc chắn muốn rút $amount VNĐ về tài khoản ngân hàng $account?';
   const String pay005 = 'Yêu cầu rút tiền đã được gửi và đang chờ xét duyệt.';
   const String pay006 = 'Yêu cầu rút tiền của bạn đã được duyệt và đang được xử lý.';
   String pay007(String reason) => 'Yêu cầu rút tiền của bạn đã bị từ chối. Lý do: $reason.';
   String pay008(String amount) => 'Bạn vừa nhận được $amount VNĐ từ phiên tư vấn đã hoàn tất.';

  // ---------------------------------------------------------------------------
  // RPT — Reports & Complaints
  // ---------------------------------------------------------------------------
   const String rpt001 = 'Không thể kết nối với cổng thanh toán. Vui lòng thử lại sau.';
   const String rpt002 = 'Báo cáo sức khỏe (PDF) đã được tạo thành công.';
   String rpt003(String id) => 'Khiếu nại của bạn đã được ghi nhận. Mã yêu cầu: $id.';
   String rpt004(String id, String status) => 'Khiếu nại $id của bạn đã được cập nhật trạng thái: $status.';
   const String rpt005 = 'Không tìm thấy thông tin thuốc phù hợp với từ khóa tìm kiếm.';

  // ---------------------------------------------------------------------------
  // ADM — Administration
  // ---------------------------------------------------------------------------
   String adm001(int count) => 'Đã tìm thấy $count kết quả phù hợp.';
   const String adm002 = 'Bạn có chắc chắn muốn khóa tài khoản người dùng này?';
   const String adm003 = 'Tài khoản đã bị khóa.';
   const String adm004 = 'Tài khoản đã được mở khóa.';
   const String adm005 = 'Hồ sơ dược sĩ đã được phê duyệt.';
   String adm006(String reason) => 'Hồ sơ dược sĩ đã bị từ chối. Lý do: $reason.';
   const String adm007 = 'Bạn có chắc chắn muốn tạm ngưng tài khoản dược sĩ này?';
   const String adm008 = 'Tài khoản dược sĩ đã bị tạm ngưng.';
   const String adm009 = 'Tài khoản dược sĩ đã được khôi phục hoạt động.';
   const String adm010 = 'Tài liệu đã được tải lên và xử lý vào cơ sở tri thức.';
   const String adm011 = 'Cấu hình AI đã được cập nhật thành công.';
   const String adm012 = 'Trạng thái phản hồi đã được cập nhật.';
   String adm013(int count) => 'Đã nhập thành công $count bản ghi thuốc từ tệp CSV.';
   const String adm014 = 'Nhập dữ liệu thất bại. Vui lòng kiểm tra định dạng tệp CSV.';
   String adm015(int count) => 'Thông báo đã được gửi đến $count người dùng.';

  // ---------------------------------------------------------------------------
  // SYS — System
  // ---------------------------------------------------------------------------
   const String sys001 = 'Mẫu thông báo đã được cập nhật.';
   const String sys002 = 'Không có kết nối mạng. Vui lòng kiểm tra và thử lại.';
   const String sys003 = 'Đã xảy ra lỗi. Vui lòng thử lại sau.';
   const String sys004 = 'Bạn không có quyền thực hiện thao tác này.';
   const String sys005 = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
   const String sys006 = 'Đang xử lý, vui lòng đợi...';
   const String sys007 = 'Không tìm thấy dữ liệu yêu cầu.';

  // ---------------------------------------------------------------------------
  // HLT — Health vitals
  // ---------------------------------------------------------------------------
   const String hlt001 = 'Đã ghi nhận chỉ số sức khỏe thành công.';
   const String hlt002 = 'Giá trị không hợp lệ. Vui lòng kiểm tra lại.';
   const String hlt003 = 'Chỉ số này nằm ngoài phạm vi bình thường. Vui lòng tham khảo ý kiến bác sĩ.';
