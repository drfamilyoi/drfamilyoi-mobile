# DFOI-398 — bổ sung SRS (thanh toán gói từ hai máy)

Cho Thịnh thêm vào Appendix 5.3 và mục mua/gia hạn gói (DFOI-51). Mã số do người giữ
appendix cấp; bảng dưới dùng định danh để không trùng mã đã có (PAY_001 là "chỉ đánh giá
sau khi phiên kết thúc").

## Luật

- Mỗi **tài khoản** chỉ có một thanh toán gói đang mở. Thanh toán thứ hai bị từ chối khi
  thanh toán trước còn `PENDING` và mở chưa tới 15 phút (hạn trang của VNPay/PayOS).
  Migration 114, BE trả `409 {"error": "checkout in progress"}`.
- Theo tài khoản, không theo nhóm gia đình: gói thuộc từng người, thành viên tự mua gói
  của mình là giao dịch riêng (DFOI-374).
- Người dùng chọn chờ hoặc huỷ thanh toán đang mở. Huỷ luôn hỏi cổng trước: thanh toán
  vừa trả xong thì được ghi nhận, không bị huỷ, và không mở thanh toán thứ hai.
- Không có nhánh nào mất tiền: thanh toán được trả sau khi đã huỷ vẫn cấp kỳ, xếp nối
  sau kỳ hiện có. Không có giá tính theo tỉ lệ, nên không có trạng thái `CONFLICT` hay
  hoàn tiền tự động như mô tả ban đầu của ticket.
- S39 hiện hạn của cả chuỗi kỳ đã mua (gia hạn sớm), kèm "kỳ hiện tại tới …" khi khác.

## Thông báo mới

| Định danh | Nơi hiện | Nội dung |
|---|---|---|
| CHECKOUT_IN_PROGRESS | S38, dưới nút thanh toán | Đang có một giao dịch mua gói chưa hoàn tất. |
| CHECKOUT_IN_PROGRESS (hộp thoại) | S38 | **Đang có giao dịch chưa xong** — Thanh toán {gói} {số tiền} qua {cổng}, mở lúc {HH:mm}, chưa hoàn tất — trên máy này hoặc một máy khác cùng tài khoản. Nếu đang trả ở máy kia, hãy hoàn tất ở đó. Huỷ giao dịch đó để thanh toán lại? Nếu nó vừa được trả xong, gói vẫn được kích hoạt và không có gì bị huỷ. Nút: **Để sau** / **Huỷ và thanh toán lại** |
| CHECKOUT_ALREADY_PAID | S38, toast | Giao dịch trước đã thanh toán xong — gói đã được kích hoạt. |
