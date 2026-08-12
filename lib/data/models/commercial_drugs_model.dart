// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: commercial_drugs

class CommercialDrugsModel {
  final String id;
  final String? monographId;
  final String tenThuoc;
  final String? hoatChatChinh;
  final String? dangBaoChe;
  final String? duongDung;
  final String? dongGoi;
  final String? hamLuong;
  final String? tieuChuan;
  final String? tuoiTho;
  final String? ghiChu;
  final String? soDangKy;
  final String? soDangKyCu;
  final String? soQuyetDinh;
  final DateTime? ngayCapSoDangKy;
  final String? congTyDangKy;
  final String? nuocDangKy;
  final String? congTySanXuat;
  final String? nuocSanXuat;
  final int? phanLoaiThuocEnum;
  final bool? isActive;
  final bool? isDaRutSoDangKy;
  final DateTime? createdAt;
  final String? diaChiDangKy;
  final String? diaChiSanXuat;
  final String? dotCap;
  final bool? isDuocPhep;
  final bool? isHetHan;
  final String? maSoHoSoGiaHan;
  final DateTime? ngayGiaHanSoDangKy;
  final DateTime? ngayHetHanSoDangKy;
  final DateTime? ngayTiepNhanHsGiaHan;

  const CommercialDrugsModel({
    required this.id,
    this.monographId,
    required this.tenThuoc,
    this.hoatChatChinh,
    this.dangBaoChe,
    this.duongDung,
    this.dongGoi,
    this.hamLuong,
    this.tieuChuan,
    this.tuoiTho,
    this.ghiChu,
    this.soDangKy,
    this.soDangKyCu,
    this.soQuyetDinh,
    this.ngayCapSoDangKy,
    this.congTyDangKy,
    this.nuocDangKy,
    this.congTySanXuat,
    this.nuocSanXuat,
    this.phanLoaiThuocEnum,
    this.isActive,
    this.isDaRutSoDangKy,
    this.createdAt,
    this.diaChiDangKy,
    this.diaChiSanXuat,
    this.dotCap,
    this.isDuocPhep,
    this.isHetHan,
    this.maSoHoSoGiaHan,
    this.ngayGiaHanSoDangKy,
    this.ngayHetHanSoDangKy,
    this.ngayTiepNhanHsGiaHan,
  });

  factory CommercialDrugsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return CommercialDrugsModel(
      id: json['id'] as String,
      monographId: json['monograph_id'] as String?,
      tenThuoc: json['ten_thuoc'] as String,
      hoatChatChinh: json['hoat_chat_chinh'] as String?,
      dangBaoChe: json['dang_bao_che'] as String?,
      duongDung: json['duong_dung'] as String?,
      dongGoi: json['dong_goi'] as String?,
      hamLuong: json['ham_luong'] as String?,
      tieuChuan: json['tieu_chuan'] as String?,
      tuoiTho: json['tuoi_tho'] as String?,
      ghiChu: json['ghi_chu'] as String?,
      soDangKy: json['so_dang_ky'] as String?,
      soDangKyCu: json['so_dang_ky_cu'] as String?,
      soQuyetDinh: json['so_quyet_dinh'] as String?,
      ngayCapSoDangKy: json['ngay_cap_so_dang_ky'] == null ? null : DateTime.parse(json['ngay_cap_so_dang_ky'] as String),
      congTyDangKy: json['cong_ty_dang_ky'] as String?,
      nuocDangKy: json['nuoc_dang_ky'] as String?,
      congTySanXuat: json['cong_ty_san_xuat'] as String?,
      nuocSanXuat: json['nuoc_san_xuat'] as String?,
      phanLoaiThuocEnum: json['phan_loai_thuoc_enum'] as int?,
      isActive: json['is_active'] as bool?,
      isDaRutSoDangKy: json['is_da_rut_so_dang_ky'] as bool?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
      diaChiDangKy: json['dia_chi_dang_ky'] as String?,
      diaChiSanXuat: json['dia_chi_san_xuat'] as String?,
      dotCap: json['dot_cap'] as String?,
      isDuocPhep: json['is_duoc_phep'] as bool?,
      isHetHan: json['is_het_han'] as bool?,
      maSoHoSoGiaHan: json['ma_so_ho_so_gia_han'] as String?,
      ngayGiaHanSoDangKy: json['ngay_gia_han_so_dang_ky'] == null ? null : DateTime.parse(json['ngay_gia_han_so_dang_ky'] as String),
      ngayHetHanSoDangKy: json['ngay_het_han_so_dang_ky'] == null ? null : DateTime.parse(json['ngay_het_han_so_dang_ky'] as String),
      ngayTiepNhanHsGiaHan: json['ngay_tiep_nhan_hs_gia_han'] == null ? null : DateTime.parse(json['ngay_tiep_nhan_hs_gia_han'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'monograph_id': monographId,
      'ten_thuoc': tenThuoc,
      'hoat_chat_chinh': hoatChatChinh,
      'dang_bao_che': dangBaoChe,
      'duong_dung': duongDung,
      'dong_goi': dongGoi,
      'ham_luong': hamLuong,
      'tieu_chuan': tieuChuan,
      'tuoi_tho': tuoiTho,
      'ghi_chu': ghiChu,
      'so_dang_ky': soDangKy,
      'so_dang_ky_cu': soDangKyCu,
      'so_quyet_dinh': soQuyetDinh,
      'ngay_cap_so_dang_ky': ngayCapSoDangKy?.toIso8601String(),
      'cong_ty_dang_ky': congTyDangKy,
      'nuoc_dang_ky': nuocDangKy,
      'cong_ty_san_xuat': congTySanXuat,
      'nuoc_san_xuat': nuocSanXuat,
      'phan_loai_thuoc_enum': phanLoaiThuocEnum,
      'is_active': isActive,
      'is_da_rut_so_dang_ky': isDaRutSoDangKy,
      'created_at': createdAt?.toIso8601String(),
      'dia_chi_dang_ky': diaChiDangKy,
      'dia_chi_san_xuat': diaChiSanXuat,
      'dot_cap': dotCap,
      'is_duoc_phep': isDuocPhep,
      'is_het_han': isHetHan,
      'ma_so_ho_so_gia_han': maSoHoSoGiaHan,
      'ngay_gia_han_so_dang_ky': ngayGiaHanSoDangKy?.toIso8601String(),
      'ngay_het_han_so_dang_ky': ngayHetHanSoDangKy?.toIso8601String(),
      'ngay_tiep_nhan_hs_gia_han': ngayTiepNhanHsGiaHan?.toIso8601String(),
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    if (monographId != null) {
      json['monograph_id'] = monographId;
    }
    json['ten_thuoc'] = tenThuoc;
    if (hoatChatChinh != null) {
      json['hoat_chat_chinh'] = hoatChatChinh;
    }
    if (dangBaoChe != null) {
      json['dang_bao_che'] = dangBaoChe;
    }
    if (duongDung != null) {
      json['duong_dung'] = duongDung;
    }
    if (dongGoi != null) {
      json['dong_goi'] = dongGoi;
    }
    if (hamLuong != null) {
      json['ham_luong'] = hamLuong;
    }
    if (tieuChuan != null) {
      json['tieu_chuan'] = tieuChuan;
    }
    if (tuoiTho != null) {
      json['tuoi_tho'] = tuoiTho;
    }
    if (ghiChu != null) {
      json['ghi_chu'] = ghiChu;
    }
    if (soDangKy != null) {
      json['so_dang_ky'] = soDangKy;
    }
    if (soDangKyCu != null) {
      json['so_dang_ky_cu'] = soDangKyCu;
    }
    if (soQuyetDinh != null) {
      json['so_quyet_dinh'] = soQuyetDinh;
    }
    if (ngayCapSoDangKy != null) {
      json['ngay_cap_so_dang_ky'] = ngayCapSoDangKy?.toIso8601String();
    }
    if (congTyDangKy != null) {
      json['cong_ty_dang_ky'] = congTyDangKy;
    }
    if (nuocDangKy != null) {
      json['nuoc_dang_ky'] = nuocDangKy;
    }
    if (congTySanXuat != null) {
      json['cong_ty_san_xuat'] = congTySanXuat;
    }
    if (nuocSanXuat != null) {
      json['nuoc_san_xuat'] = nuocSanXuat;
    }
    if (phanLoaiThuocEnum != null) {
      json['phan_loai_thuoc_enum'] = phanLoaiThuocEnum;
    }
    if (isActive != null) {
      json['is_active'] = isActive;
    }
    if (isDaRutSoDangKy != null) {
      json['is_da_rut_so_dang_ky'] = isDaRutSoDangKy;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (diaChiDangKy != null) {
      json['dia_chi_dang_ky'] = diaChiDangKy;
    }
    if (diaChiSanXuat != null) {
      json['dia_chi_san_xuat'] = diaChiSanXuat;
    }
    if (dotCap != null) {
      json['dot_cap'] = dotCap;
    }
    if (isDuocPhep != null) {
      json['is_duoc_phep'] = isDuocPhep;
    }
    if (isHetHan != null) {
      json['is_het_han'] = isHetHan;
    }
    if (maSoHoSoGiaHan != null) {
      json['ma_so_ho_so_gia_han'] = maSoHoSoGiaHan;
    }
    if (ngayGiaHanSoDangKy != null) {
      json['ngay_gia_han_so_dang_ky'] = ngayGiaHanSoDangKy?.toIso8601String();
    }
    if (ngayHetHanSoDangKy != null) {
      json['ngay_het_han_so_dang_ky'] = ngayHetHanSoDangKy?.toIso8601String();
    }
    if (ngayTiepNhanHsGiaHan != null) {
      json['ngay_tiep_nhan_hs_gia_han'] = ngayTiepNhanHsGiaHan?.toIso8601String();
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || monographId != null) {
      json['monograph_id'] = monographId;
    }
    json['ten_thuoc'] = tenThuoc;
    if (includeNulls || hoatChatChinh != null) {
      json['hoat_chat_chinh'] = hoatChatChinh;
    }
    if (includeNulls || dangBaoChe != null) {
      json['dang_bao_che'] = dangBaoChe;
    }
    if (includeNulls || duongDung != null) {
      json['duong_dung'] = duongDung;
    }
    if (includeNulls || dongGoi != null) {
      json['dong_goi'] = dongGoi;
    }
    if (includeNulls || hamLuong != null) {
      json['ham_luong'] = hamLuong;
    }
    if (includeNulls || tieuChuan != null) {
      json['tieu_chuan'] = tieuChuan;
    }
    if (includeNulls || tuoiTho != null) {
      json['tuoi_tho'] = tuoiTho;
    }
    if (includeNulls || ghiChu != null) {
      json['ghi_chu'] = ghiChu;
    }
    if (includeNulls || soDangKy != null) {
      json['so_dang_ky'] = soDangKy;
    }
    if (includeNulls || soDangKyCu != null) {
      json['so_dang_ky_cu'] = soDangKyCu;
    }
    if (includeNulls || soQuyetDinh != null) {
      json['so_quyet_dinh'] = soQuyetDinh;
    }
    if (includeNulls || ngayCapSoDangKy != null) {
      json['ngay_cap_so_dang_ky'] = ngayCapSoDangKy?.toIso8601String();
    }
    if (includeNulls || congTyDangKy != null) {
      json['cong_ty_dang_ky'] = congTyDangKy;
    }
    if (includeNulls || nuocDangKy != null) {
      json['nuoc_dang_ky'] = nuocDangKy;
    }
    if (includeNulls || congTySanXuat != null) {
      json['cong_ty_san_xuat'] = congTySanXuat;
    }
    if (includeNulls || nuocSanXuat != null) {
      json['nuoc_san_xuat'] = nuocSanXuat;
    }
    if (includeNulls || phanLoaiThuocEnum != null) {
      json['phan_loai_thuoc_enum'] = phanLoaiThuocEnum;
    }
    if (includeNulls || isActive != null) {
      json['is_active'] = isActive;
    }
    if (includeNulls || isDaRutSoDangKy != null) {
      json['is_da_rut_so_dang_ky'] = isDaRutSoDangKy;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (includeNulls || diaChiDangKy != null) {
      json['dia_chi_dang_ky'] = diaChiDangKy;
    }
    if (includeNulls || diaChiSanXuat != null) {
      json['dia_chi_san_xuat'] = diaChiSanXuat;
    }
    if (includeNulls || dotCap != null) {
      json['dot_cap'] = dotCap;
    }
    if (includeNulls || isDuocPhep != null) {
      json['is_duoc_phep'] = isDuocPhep;
    }
    if (includeNulls || isHetHan != null) {
      json['is_het_han'] = isHetHan;
    }
    if (includeNulls || maSoHoSoGiaHan != null) {
      json['ma_so_ho_so_gia_han'] = maSoHoSoGiaHan;
    }
    if (includeNulls || ngayGiaHanSoDangKy != null) {
      json['ngay_gia_han_so_dang_ky'] = ngayGiaHanSoDangKy?.toIso8601String();
    }
    if (includeNulls || ngayHetHanSoDangKy != null) {
      json['ngay_het_han_so_dang_ky'] = ngayHetHanSoDangKy?.toIso8601String();
    }
    if (includeNulls || ngayTiepNhanHsGiaHan != null) {
      json['ngay_tiep_nhan_hs_gia_han'] = ngayTiepNhanHsGiaHan?.toIso8601String();
    }
    return json;
  }

  CommercialDrugsModel copyWith({
    Object? id = _unset,
    Object? monographId = _unset,
    Object? tenThuoc = _unset,
    Object? hoatChatChinh = _unset,
    Object? dangBaoChe = _unset,
    Object? duongDung = _unset,
    Object? dongGoi = _unset,
    Object? hamLuong = _unset,
    Object? tieuChuan = _unset,
    Object? tuoiTho = _unset,
    Object? ghiChu = _unset,
    Object? soDangKy = _unset,
    Object? soDangKyCu = _unset,
    Object? soQuyetDinh = _unset,
    Object? ngayCapSoDangKy = _unset,
    Object? congTyDangKy = _unset,
    Object? nuocDangKy = _unset,
    Object? congTySanXuat = _unset,
    Object? nuocSanXuat = _unset,
    Object? phanLoaiThuocEnum = _unset,
    Object? isActive = _unset,
    Object? isDaRutSoDangKy = _unset,
    Object? createdAt = _unset,
    Object? diaChiDangKy = _unset,
    Object? diaChiSanXuat = _unset,
    Object? dotCap = _unset,
    Object? isDuocPhep = _unset,
    Object? isHetHan = _unset,
    Object? maSoHoSoGiaHan = _unset,
    Object? ngayGiaHanSoDangKy = _unset,
    Object? ngayHetHanSoDangKy = _unset,
    Object? ngayTiepNhanHsGiaHan = _unset,
  }) {
    return CommercialDrugsModel(
      id: id == _unset ? this.id : id as String,
      monographId: monographId == _unset ? this.monographId : monographId as String?,
      tenThuoc: tenThuoc == _unset ? this.tenThuoc : tenThuoc as String,
      hoatChatChinh: hoatChatChinh == _unset ? this.hoatChatChinh : hoatChatChinh as String?,
      dangBaoChe: dangBaoChe == _unset ? this.dangBaoChe : dangBaoChe as String?,
      duongDung: duongDung == _unset ? this.duongDung : duongDung as String?,
      dongGoi: dongGoi == _unset ? this.dongGoi : dongGoi as String?,
      hamLuong: hamLuong == _unset ? this.hamLuong : hamLuong as String?,
      tieuChuan: tieuChuan == _unset ? this.tieuChuan : tieuChuan as String?,
      tuoiTho: tuoiTho == _unset ? this.tuoiTho : tuoiTho as String?,
      ghiChu: ghiChu == _unset ? this.ghiChu : ghiChu as String?,
      soDangKy: soDangKy == _unset ? this.soDangKy : soDangKy as String?,
      soDangKyCu: soDangKyCu == _unset ? this.soDangKyCu : soDangKyCu as String?,
      soQuyetDinh: soQuyetDinh == _unset ? this.soQuyetDinh : soQuyetDinh as String?,
      ngayCapSoDangKy: ngayCapSoDangKy == _unset ? this.ngayCapSoDangKy : ngayCapSoDangKy as DateTime?,
      congTyDangKy: congTyDangKy == _unset ? this.congTyDangKy : congTyDangKy as String?,
      nuocDangKy: nuocDangKy == _unset ? this.nuocDangKy : nuocDangKy as String?,
      congTySanXuat: congTySanXuat == _unset ? this.congTySanXuat : congTySanXuat as String?,
      nuocSanXuat: nuocSanXuat == _unset ? this.nuocSanXuat : nuocSanXuat as String?,
      phanLoaiThuocEnum: phanLoaiThuocEnum == _unset ? this.phanLoaiThuocEnum : phanLoaiThuocEnum as int?,
      isActive: isActive == _unset ? this.isActive : isActive as bool?,
      isDaRutSoDangKy: isDaRutSoDangKy == _unset ? this.isDaRutSoDangKy : isDaRutSoDangKy as bool?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
      diaChiDangKy: diaChiDangKy == _unset ? this.diaChiDangKy : diaChiDangKy as String?,
      diaChiSanXuat: diaChiSanXuat == _unset ? this.diaChiSanXuat : diaChiSanXuat as String?,
      dotCap: dotCap == _unset ? this.dotCap : dotCap as String?,
      isDuocPhep: isDuocPhep == _unset ? this.isDuocPhep : isDuocPhep as bool?,
      isHetHan: isHetHan == _unset ? this.isHetHan : isHetHan as bool?,
      maSoHoSoGiaHan: maSoHoSoGiaHan == _unset ? this.maSoHoSoGiaHan : maSoHoSoGiaHan as String?,
      ngayGiaHanSoDangKy: ngayGiaHanSoDangKy == _unset ? this.ngayGiaHanSoDangKy : ngayGiaHanSoDangKy as DateTime?,
      ngayHetHanSoDangKy: ngayHetHanSoDangKy == _unset ? this.ngayHetHanSoDangKy : ngayHetHanSoDangKy as DateTime?,
      ngayTiepNhanHsGiaHan: ngayTiepNhanHsGiaHan == _unset ? this.ngayTiepNhanHsGiaHan : ngayTiepNhanHsGiaHan as DateTime?,
    );
  }

  static const _unset = Object();
}
