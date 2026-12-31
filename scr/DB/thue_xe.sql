-- phpMyAdmin SQL Dump
-- version 5.2.3
-- https://www.phpmyadmin.net/
--
-- Host: localhost:3306
-- Generation Time: Dec 14, 2026 at 01:16 AM
-- Server version: 8.4.3
-- PHP Version: 8.3.30

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Database: `thue_xe`
--

DELIMITER $$
--
-- Procedures
--
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_admin_duyet_don` (IN `p_dat_xe_id` INT, IN `p_admin_id` INT, IN `p_ma_tham_chieu` VARCHAR(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci)   BEGIN
  DECLARE v_role VARCHAR(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  DECLARE v_tt   VARCHAR(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  DECLARE v_xe   INT;
  DECLARE v_thue DATE;
  DECLARE v_tra  DATE;
  DECLARE v_sl   INT;
  DECLARE v_ban  INT;
  DECLARE v_coc_can DECIMAL(12,2);
  DECLARE v_coc_co  DECIMAL(12,2);
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  SELECT role INTO v_role FROM users WHERE id = p_admin_id;
  IF v_role IS NULL OR v_role <> 'admin' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Chỉ admin mới được duyệt đơn';
  END IF;

  START TRANSACTION;

  SELECT trang_thai, xe_id, ngay_thue, ngay_tra INTO v_tt, v_xe, v_thue, v_tra
  FROM dat_xe WHERE id = p_dat_xe_id FOR UPDATE;

  IF v_tt IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Không tìm thấy đơn thuê';
  END IF;
  IF v_tt <> 'cho_xac_nhan' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Chỉ duyệt được đơn đang chờ xác nhận';
  END IF;

  -- (a) đủ cọc theo hợp đồng
  SELECT tien_coc INTO v_coc_can FROM hop_dong_thue_xe
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai = 'cho_ky';
  IF v_coc_can IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Đơn chưa có hợp đồng chờ ký';
  END IF;
  SELECT COALESCE(SUM(so_tien), 0) INTO v_coc_co FROM thanh_toan
  WHERE dat_xe_id = p_dat_xe_id AND loai_thanh_toan = 'dat_coc' AND trang_thai = 'thanh_cong';
  IF v_coc_co < v_coc_can THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Chưa nhận đủ tiền cọc, không thể duyệt';
  END IF;

  -- (b) còn xe (khóa dòng xe để hai lần duyệt cùng lúc không vượt số lượng)
  SELECT so_luong INTO v_sl FROM xe WHERE id = v_xe FOR UPDATE;
  SELECT COUNT(*) INTO v_ban FROM dat_xe
  WHERE xe_id = v_xe AND id <> p_dat_xe_id
    AND trang_thai IN ('da_xac_nhan', 'dang_thue')
    AND ngay_thue <= v_tra AND ngay_tra >= v_thue;
  IF v_ban >= v_sl THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Xe đã hết trong khoảng ngày này';
  END IF;

  -- (c) duyệt + ký
  UPDATE dat_xe SET trang_thai = 'da_xac_nhan' WHERE id = p_dat_xe_id;

  UPDATE hop_dong_thue_xe SET trang_thai = 'da_ky', ngay_ky = NOW()
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai = 'cho_ky';

  UPDATE thanh_toan
  SET ma_tham_chieu = COALESCE(NULLIF(p_ma_tham_chieu, ''), ma_tham_chieu),
      ghi_chu = CONCAT(IFNULL(ghi_chu, ''), '\nAdmin đã đối soát cọc ',
                       DATE_FORMAT(NOW(), '%d/%m/%Y %H:%i'), '.')
  WHERE dat_xe_id = p_dat_xe_id AND loai_thanh_toan = 'dat_coc' AND trang_thai = 'thanh_cong';

  COMMIT;
  SELECT 'OK' AS ket_qua;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_admin_tu_choi_don` (IN `p_dat_xe_id` INT, IN `p_admin_id` INT, IN `p_ly_do` VARCHAR(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci, IN `p_da_nhan_tien` TINYINT)   BEGIN
  DECLARE v_role VARCHAR(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  DECLARE v_tt   VARCHAR(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  DECLARE v_coc  DECIMAL(12,2);
  DECLARE v_hd   INT;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  SELECT role INTO v_role FROM users WHERE id = p_admin_id;
  IF v_role IS NULL OR v_role <> 'admin' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Chỉ admin mới được từ chối đơn';
  END IF;
  IF p_ly_do IS NULL OR p_ly_do = '' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Phải nhập lý do từ chối';
  END IF;

  START TRANSACTION;

  SELECT trang_thai INTO v_tt FROM dat_xe WHERE id = p_dat_xe_id FOR UPDATE;
  IF v_tt IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Không tìm thấy đơn thuê';
  END IF;
  IF v_tt NOT IN ('cho_xac_nhan', 'da_xac_nhan') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Đơn ở trạng thái hiện tại không thể từ chối';
  END IF;

  SELECT COALESCE(SUM(so_tien), 0) INTO v_coc FROM thanh_toan
  WHERE dat_xe_id = p_dat_xe_id AND loai_thanh_toan = 'dat_coc' AND trang_thai = 'thanh_cong';
  SELECT id INTO v_hd FROM hop_dong_thue_xe WHERE dat_xe_id = p_dat_xe_id;

  UPDATE dat_xe SET trang_thai = 'da_huy' WHERE id = p_dat_xe_id;

  UPDATE hop_dong_thue_xe SET trang_thai = 'da_huy'
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai IN ('cho_ky', 'da_ky');

  UPDATE thanh_toan SET trang_thai = 'da_huy'
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai = 'cho_thanh_toan';

  UPDATE yeu_cau_giao_xe SET trang_thai = 'da_huy'
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai IN ('cho_xac_nhan', 'da_xac_nhan');

  IF v_coc > 0 THEN
    IF p_da_nhan_tien = 1 THEN
      -- giao dịch cọc cũ giữ nguyên thanh_cong; hoàn tiền là một dòng riêng
      INSERT INTO thanh_toan
        (ma_giao_dich, dat_xe_id, hop_dong_id, loai_thanh_toan, phuong_thuc,
         so_tien, trang_thai, ghi_chu)
      VALUES
        (CONCAT('HT', DATE_FORMAT(NOW(), '%y%m%d%H%i%s'), LPAD(p_dat_xe_id, 4, '0')),
         p_dat_xe_id, v_hd, 'hoan_tien', 'chuyen_khoan',
         v_coc, 'cho_thanh_toan',
         CONCAT('Hoàn cọc do cửa hàng từ chối đơn: ', p_ly_do,
                '. Admin chuyển khoản xong thì đổi sang thanh_cong.'));
    ELSE
      UPDATE thanh_toan
      SET trang_thai = 'that_bai',
          ghi_chu = CONCAT(IFNULL(ghi_chu, ''), '\nAdmin từ chối đơn (', p_ly_do,
                           '); xác nhận chưa nhận được tiền.')
      WHERE dat_xe_id = p_dat_xe_id AND loai_thanh_toan = 'dat_coc' AND trang_thai = 'thanh_cong';
    END IF;
  END IF;

  COMMIT;
  SELECT 'OK' AS ket_qua, v_coc AS tien_coc_can_hoan;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_khach_huy_don` (IN `p_dat_xe_id` INT, IN `p_khach_id` INT, IN `p_ly_do` VARCHAR(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci)   BEGIN
  DECLARE v_tt    VARCHAR(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  DECLARE v_khach INT;
  DECLARE v_coc   DECIMAL(12,2);
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  SELECT trang_thai, khach_hang_id INTO v_tt, v_khach
  FROM dat_xe WHERE id = p_dat_xe_id FOR UPDATE;

  IF v_tt IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Không tìm thấy đơn thuê';
  END IF;
  IF v_khach <> p_khach_id THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bạn không có quyền hủy đơn này';
  END IF;
  IF v_tt NOT IN ('cho_xac_nhan', 'da_xac_nhan') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Đơn ở trạng thái hiện tại không thể hủy';
  END IF;

  SELECT COALESCE(SUM(so_tien), 0) INTO v_coc
  FROM thanh_toan
  WHERE dat_xe_id = p_dat_xe_id AND loai_thanh_toan = 'dat_coc' AND trang_thai = 'thanh_cong';

  UPDATE dat_xe SET trang_thai = 'da_huy' WHERE id = p_dat_xe_id;

  UPDATE hop_dong_thue_xe SET trang_thai = 'da_huy'
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai IN ('cho_ky', 'da_ky');

  UPDATE thanh_toan SET trang_thai = 'da_huy'
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai = 'cho_thanh_toan';

  -- lý do hủy + ngày hủy được ghi vào ghi_chu của giao dịch cọc
  UPDATE thanh_toan
  SET ghi_chu = CONCAT(IFNULL(ghi_chu, ''),
        '\nKhách hủy đơn ', DATE_FORMAT(NOW(), '%d/%m/%Y %H:%i'),
        ': mất cọc theo chính sách. Lý do: ',
        COALESCE(NULLIF(p_ly_do, ''), 'Khách hàng hủy đơn'))
  WHERE dat_xe_id = p_dat_xe_id AND loai_thanh_toan = 'dat_coc' AND trang_thai = 'thanh_cong';

  UPDATE yeu_cau_giao_xe SET trang_thai = 'da_huy'
  WHERE dat_xe_id = p_dat_xe_id AND trang_thai IN ('cho_xac_nhan', 'da_xac_nhan');

  COMMIT;
  SELECT 'OK' AS ket_qua, v_coc AS tien_coc_bi_giu;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `bien_ban_ban_giao`
--

CREATE TABLE `bien_ban_ban_giao` (
  `id` int NOT NULL,
  `ma_bien_ban` varchar(40) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `dat_xe_id` int NOT NULL,
  `loai_bien_ban` enum('giao_xe','nhan_xe') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `so_km` int DEFAULT NULL,
  `muc_nhien_lieu` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `tinh_trang_ngoai_that` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `tinh_trang_noi_that` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `phu_kien` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `ghi_chu` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `nguoi_thuc_hien_id` int DEFAULT NULL,
  `ngay_lap` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `bien_ban_ban_giao`
--

INSERT INTO `bien_ban_ban_giao` (`id`, `ma_bien_ban`, `dat_xe_id`, `loai_bien_ban`, `so_km`, `muc_nhien_lieu`, `tinh_trang_ngoai_that`, `tinh_trang_noi_that`, `phu_kien`, `ghi_chu`, `nguoi_thuc_hien_id`, `ngay_lap`) VALUES
(1, 'BG-20261110023143-83-53', 83, 'giao_xe', 15000, 'Đầy bình / 100%', 'đẹp', 'tốt', '', '', 2, '2026-11-10 09:31:43');

-- --------------------------------------------------------

--
-- Table structure for table `cai_dat_he_thong`
--

CREATE TABLE `cai_dat_he_thong` (
  `id` int NOT NULL,
  `ten_cai_dat` varchar(100) NOT NULL,
  `gia_tri` text,
  `ngay_cap_nhat` timestamp NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `nguoi_cap_nhat_id` int DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Dumping data for table `cai_dat_he_thong`
--

INSERT INTO `cai_dat_he_thong` (`id`, `ten_cai_dat`, `gia_tri`, `ngay_cap_nhat`, `nguoi_cap_nhat_id`) VALUES
(1, 'ten_website', 'Hệ thống quản lý thuê xe', '2026-11-05 07:50:10', NULL),
(2, 'mo_ta', 'Nền tảng quản lý dịch vụ cho thuê xe ô tô', '2026-11-05 07:50:10', NULL),
(3, 'email_he_thong', '', '2026-11-05 07:50:10', NULL),
(4, 'hotline', '', '2026-11-05 07:50:10', NULL),
(5, 'dia_chi', '', '2026-11-05 07:50:10', NULL),
(6, 'so_ngay_dat_truoc', '30', '2026-11-05 07:50:10', NULL),
(7, 'thoi_gian_huy', '24', '2026-11-05 07:50:10', NULL),
(8, 'ty_le_tien_coc', '50', '2026-11-05 07:50:10', NULL),
(9, 'don_vi_tien_te', 'VND', '2026-11-05 07:50:10', NULL),
(10, 'cho_phep_dat_xe', '1', '2026-11-05 07:50:10', NULL),
(11, 'bat_bao_tri', '0', '2026-11-05 07:50:10', NULL),
(12, 'bat_thanh_toan_qr', '1', '2026-11-05 07:50:10', NULL),
(13, 'ten_ngan_hang', 'Kienlongbank', '2026-11-05 07:50:10', NULL),
(14, 'ma_ngan_hang', 'kienlongbank', '2026-11-05 07:50:10', NULL),
(15, 'so_tai_khoan', '0961909748', '2026-11-05 07:50:10', NULL),
(16, 'chu_tai_khoan', 'Huynh Van Moi', '2026-11-05 07:50:10', NULL),
(17, 'noi_dung_chuyen_khoan', 'ThanhToanThueXe', '2026-11-05 07:50:10', NULL);

-- --------------------------------------------------------

--
-- Table structure for table `chi_tiet_chuyen_co_tai_xe`
--

CREATE TABLE `chi_tiet_chuyen_co_tai_xe` (
  `id` int NOT NULL,
  `dat_xe_id` int NOT NULL,
  `loai_dich_vu` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `email_lien_he` varchar(150) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `so_hanh_khach` int NOT NULL DEFAULT '1',
  `gio_don` time NOT NULL,
  `diem_don` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `diem_den` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `hinh_thuc_chuyen_di` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT 'Một chiều',
  `ghi_chu` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `ngay_tao` timestamp NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `chi_tiet_chuyen_co_tai_xe`
--

INSERT INTO `chi_tiet_chuyen_co_tai_xe` (`id`, `dat_xe_id`, `loai_dich_vu`, `email_lien_he`, `so_hanh_khach`, `gio_don`, `diem_don`, `diem_den`, `hinh_thuc_chuyen_di`, `ghi_chu`, `ngay_tao`) VALUES
(1, 99, 'Du lịch và tham quan', 'khach@gmail.com', 4, '03:54:00', 'ấp ba trạch, xã long Hiệp, tỉnh vĩnh long', 'tây ninh', 'Hai chiều', '', '2026-12-10 07:54:52');

-- --------------------------------------------------------

--
-- Table structure for table `danh_gia`
--

CREATE TABLE `danh_gia` (
  `id` int NOT NULL,
  `user_id` int NOT NULL,
  `dat_xe_id` int NOT NULL,
  `xe_id` int NOT NULL,
  `so_sao` tinyint UNSIGNED NOT NULL,
  `noi_dung` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `phan_hoi` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `trang_thai` enum('cho_duyet','hien_thi','an') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'cho_duyet',
  `ngay_tao` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `ngay_cap_nhat` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Table structure for table `dat_xe`
--

CREATE TABLE `dat_xe` (
  `id` int NOT NULL,
  `chu_xe_id` int NOT NULL,
  `xe_id` int NOT NULL,
  `khach_hang_id` int NOT NULL,
  `tai_xe_id` int DEFAULT NULL,
  `ngay_thue` date NOT NULL,
  `ngay_tra` date NOT NULL,
  `ngay_dat` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `trang_thai` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'dang_thue'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `dat_xe`
--

INSERT INTO `dat_xe` (`id`, `chu_xe_id`, `xe_id`, `khach_hang_id`, `tai_xe_id`, `ngay_thue`, `ngay_tra`, `ngay_dat`, `trang_thai`) VALUES
(53, 3, 7, 1, NULL, '2025-12-31', '2026-01-02', '2025-12-30 11:36:55', 'dang_thue'),
(54, 3, 110, 4, NULL, '2025-12-25', '2026-01-02', '2025-12-30 13:44:20', 'dang_thue'),
(55, 3, 12, 4, NULL, '2026-01-02', '2026-01-04', '2025-12-30 13:45:14', 'dang_thue'),
(56, 3, 102, 1, NULL, '2026-01-02', '2026-01-03', '2025-12-30 14:13:35', 'dang_thue'),
(57, 3, 11, 1, NULL, '2025-12-31', '2026-01-02', '2025-12-30 14:14:30', 'da_hoan_thanh'),
(58, 3, 1, 4, NULL, '2025-12-31', '2026-01-01', '2025-12-30 23:08:31', 'cho_xac_nhan'),
(59, 3, 10, 4, NULL, '2025-12-31', '2025-12-31', '2025-12-30 23:10:50', 'dang_thue'),
(60, 3, 112, 4, NULL, '2025-12-26', '2025-12-31', '2025-12-31 00:05:01', 'dang_thue'),
(61, 3, 111, 1, NULL, '2026-01-02', '2026-01-04', '2026-01-03 00:37:42', 'dang_thue'),
(62, 3, 119, 5, NULL, '2026-11-03', '2026-11-04', '2026-11-03 21:04:08', 'dang_thue'),
(63, 3, 1, 5, NULL, '2026-11-04', '2026-11-06', '2026-11-03 21:23:51', 'dang_thue'),
(64, 3, 134, 5, NULL, '2026-11-03', '2026-11-05', '2026-11-03 22:12:09', 'dang_thue'),
(66, 3, 123, 5, NULL, '2026-11-11', '2026-11-12', '2026-11-10 07:47:32', 'da_huy'),
(67, 3, 124, 5, NULL, '2026-11-11', '2026-11-14', '2026-11-10 07:55:23', 'dang_thue'),
(68, 3, 118, 5, NULL, '2026-11-11', '2026-11-12', '2026-11-10 08:08:55', 'dang_thue'),
(69, 3, 115, 5, NULL, '2026-11-11', '2026-11-13', '2026-11-10 08:20:10', 'cho_xac_nhan'),
(70, 3, 123, 5, NULL, '2026-11-11', '2026-11-13', '2026-11-10 08:38:11', 'cho_xac_nhan'),
(71, 3, 124, 5, NULL, '2026-11-18', '2026-11-19', '2026-11-10 08:42:46', 'cho_xac_nhan'),
(72, 3, 122, 5, NULL, '2026-11-11', '2026-11-13', '2026-11-10 08:48:31', 'cho_xac_nhan'),
(73, 3, 8, 5, NULL, '2026-11-11', '2026-11-13', '2026-11-10 08:57:54', 'da_huy'),
(74, 3, 123, 5, NULL, '2026-11-11', '2026-11-19', '2026-11-10 08:58:15', 'cho_xac_nhan'),
(75, 3, 123, 5, NULL, '2026-11-11', '2026-11-12', '2026-11-10 08:58:42', 'cho_xac_nhan'),
(76, 3, 115, 5, NULL, '2026-11-12', '2026-11-13', '2026-11-10 09:00:03', 'da_huy'),
(77, 3, 115, 5, NULL, '2026-11-12', '2026-11-13', '2026-11-10 09:00:48', 'da_huy'),
(78, 3, 115, 5, NULL, '2026-11-12', '2026-11-13', '2026-11-10 09:01:21', 'da_huy'),
(79, 3, 123, 5, NULL, '2026-11-11', '2026-11-20', '2026-11-10 09:01:46', 'da_huy'),
(80, 3, 124, 5, NULL, '2026-11-11', '2026-11-12', '2026-11-10 09:12:16', 'cho_xac_nhan'),
(81, 3, 135, 5, NULL, '2026-11-18', '2026-11-19', '2026-11-10 09:16:46', 'da_huy'),
(82, 3, 135, 5, NULL, '2026-11-12', '2026-11-13', '2026-11-10 09:17:07', 'da_huy'),
(83, 3, 123, 5, NULL, '2026-11-11', '2026-11-13', '2026-11-10 09:19:36', 'dang_thue'),
(84, 3, 135, 5, NULL, '2026-11-11', '2026-11-12', '2026-11-10 09:34:56', 'da_huy'),
(85, 3, 136, 5, NULL, '2026-11-11', '2026-11-14', '2026-11-10 09:57:32', 'da_huy'),
(86, 3, 136, 5, NULL, '2026-11-11', '2026-11-12', '2026-11-10 10:06:47', 'da_huy'),
(87, 3, 136, 5, NULL, '2026-11-11', '2026-11-12', '2026-11-10 12:19:13', 'da_huy'),
(88, 3, 123, 5, NULL, '2026-11-13', '2026-11-14', '2026-11-12 13:56:09', 'cho_xac_nhan'),
(89, 3, 124, 5, NULL, '2027-01-01', '2027-01-02', '2026-11-30 14:41:14', 'cho_xac_nhan'),
(90, 3, 124, 5, NULL, '2027-01-01', '2027-01-03', '2026-11-30 14:41:57', 'cho_xac_nhan'),
(91, 3, 124, 5, NULL, '2027-01-01', '2027-01-02', '2026-11-30 14:42:28', 'cho_xac_nhan'),
(92, 3, 124, 5, NULL, '2027-01-05', '2027-01-06', '2026-11-30 14:42:50', 'cho_xac_nhan'),
(95, 3, 124, 6, NULL, '2026-12-10', '2026-12-11', '2026-12-09 11:08:38', 'cho_xac_nhan'),
(96, 3, 124, 6, NULL, '2026-12-10', '2026-12-11', '2026-12-09 11:21:50', 'cho_xac_nhan'),
(97, 3, 1, 5, NULL, '2026-12-10', '2026-12-11', '2026-12-09 15:03:51', 'cho_xac_nhan'),
(98, 3, 1, 5, NULL, '2026-12-09', '2026-12-11', '2026-12-09 15:04:20', 'cho_xac_nhan'),
(99, 3, 135, 1, NULL, '2026-12-11', '2026-12-12', '2026-12-10 14:54:52', 'cho_xac_nhan');

-- --------------------------------------------------------

--
-- Table structure for table `hop_dong_thue_xe`
--

CREATE TABLE `hop_dong_thue_xe` (
  `id` int NOT NULL,
  `ma_hop_dong` varchar(30) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `dat_xe_id` int NOT NULL,
  `nguoi_tao_id` int DEFAULT NULL,
  `ngay_ky` datetime DEFAULT NULL,
  `ngay_bat_dau` datetime NOT NULL,
  `ngay_ket_thuc` datetime NOT NULL,
  `tien_thue` decimal(12,2) NOT NULL DEFAULT '0.00',
  `tien_coc` decimal(12,2) NOT NULL DEFAULT '0.00',
  `dieu_khoan` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `trang_thai` enum('cho_ky','da_ky','dang_thuc_hien','hoan_tat','da_huy') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'cho_ky',
  `ngay_tao` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `hop_dong_thue_xe`
--

INSERT INTO `hop_dong_thue_xe` (`id`, `ma_hop_dong`, `dat_xe_id`, `nguoi_tao_id`, `ngay_ky`, `ngay_bat_dau`, `ngay_ket_thuc`, `tien_thue`, `tien_coc`, `dieu_khoan`, `trang_thai`, `ngay_tao`) VALUES
(1, 'HD-SAMPLE-053', 53, 2, '2025-12-30 12:00:00', '2025-12-31 08:00:00', '2026-01-02 18:00:00', 1500000.00, 500000.00, 'Khach hang co trach nhiem bao quan xe va tra xe dung han.', 'hoan_tat', '2026-10-22 08:45:15'),
(2, 'HD-SAMPLE-054', 54, 2, '2025-12-30 14:00:00', '2025-12-31 08:00:00', '2026-01-02 18:00:00', 1200000.00, 400000.00, 'Kiem tra xe va pin truoc khi ban giao.', 'hoan_tat', '2026-10-22 08:45:15'),
(3, 'HD-SAMPLE-055', 55, 2, '2025-12-30 15:00:00', '2026-01-02 08:00:00', '2026-01-04 18:00:00', 1500000.00, 500000.00, 'Khong su dung xe vao muc dich trai phap luat.', 'hoan_tat', '2026-10-22 08:45:15'),
(4, 'HD-SAMPLE-056', 56, 2, '2025-12-30 15:30:00', '2026-01-02 08:00:00', '2026-01-03 18:00:00', 900000.00, 300000.00, 'Khách hàng trả xe tình trạng như khi nhận xe', 'hoan_tat', '2026-10-22 08:45:15'),
(5, 'HD-SAMPLE-057', 57, 2, '2026-11-05 13:15:09', '2025-12-31 08:00:00', '2026-01-02 18:00:00', 1400000.00, 500000.00, 'Chi phi hu hong do loi su dung se duoc tinh rieng.', 'da_ky', '2026-10-22 08:45:15'),
(6, 'HD-20261110-000069', 69, 5, NULL, '2026-11-11 08:00:00', '2026-11-13 18:00:00', 2400000.00, 1200000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-10 01:20:10'),
(7, 'HD2026111001352248', 68, 2, NULL, '2026-11-11 08:00:00', '2026-11-12 18:00:00', 800000.00, 400000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Chi phí phát sinh do lỗi của khách hàng sẽ được hai bên thỏa thuận xử lý.', 'cho_ky', '2026-11-10 01:35:22'),
(8, 'HD-20261110-000070', 70, 5, NULL, '2026-11-11 08:00:00', '2026-11-13 18:00:00', 1700000.00, 850000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-10 01:38:11'),
(9, 'HD-20261110-000071', 71, 5, NULL, '2026-11-18 08:00:00', '2026-11-19 18:00:00', 1400000.00, 700000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-10 01:42:46'),
(10, 'HD-20261110-000072', 72, 5, NULL, '2026-11-11 08:00:00', '2026-11-13 18:00:00', 1900000.00, 950000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-10 01:48:31'),
(11, 'HD-20261110-000073', 73, 5, NULL, '2026-11-11 08:00:00', '2026-11-13 18:00:00', 1500000.00, 750000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 01:57:54'),
(12, 'HD-20261110-000074', 74, 5, NULL, '2026-11-11 08:00:00', '2026-11-19 18:00:00', 6800000.00, 3400000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-10 01:58:15'),
(13, 'HD-20261110-000075', 75, 5, NULL, '2026-11-11 08:00:00', '2026-11-12 18:00:00', 850000.00, 425000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-10 01:58:42'),
(14, 'HD-20261110-000076', 76, 5, NULL, '2026-11-12 08:00:00', '2026-11-13 18:00:00', 1200000.00, 600000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:00:03'),
(15, 'HD-20261110-000077', 77, 5, NULL, '2026-11-12 08:00:00', '2026-11-13 18:00:00', 1200000.00, 600000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:00:48'),
(16, 'HD-20261110-000078', 78, 5, NULL, '2026-11-12 08:00:00', '2026-11-13 18:00:00', 1200000.00, 600000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:01:21'),
(17, 'HD-20261110-000079', 79, 5, NULL, '2026-11-11 08:00:00', '2026-11-20 18:00:00', 7650000.00, 3825000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:01:46'),
(18, 'HD-20261110-000080', 80, 5, NULL, '2026-11-11 08:00:00', '2026-11-12 18:00:00', 1400000.00, 700000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-10 02:12:16'),
(19, 'HD-20261110-000081', 81, 5, NULL, '2026-11-18 08:00:00', '2026-11-19 18:00:00', 2100000.00, 1050000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:16:46'),
(20, 'HD-20261110-000082', 82, 5, NULL, '2026-11-12 08:00:00', '2026-11-13 18:00:00', 2100000.00, 1050000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:17:07'),
(21, 'HD-20261110-000083', 83, 5, NULL, '2026-11-11 08:00:00', '2026-11-13 18:00:00', 1700000.00, 850000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'dang_thuc_hien', '2026-11-10 02:19:36'),
(22, 'HD-20261110-000084', 84, 5, NULL, '2026-11-11 08:00:00', '2026-11-12 18:00:00', 2100000.00, 1050000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:34:56'),
(23, 'HD-20261110-000085', 85, 5, NULL, '2026-11-11 08:00:00', '2026-11-14 18:00:00', 6600000.00, 3300000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 02:57:32'),
(24, 'HD-20261110-000086', 86, 5, NULL, '2026-11-11 08:00:00', '2026-11-12 18:00:00', 2200000.00, 1100000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 03:06:47'),
(25, 'HD-20261110-000087', 87, 5, NULL, '2026-11-11 08:00:00', '2026-11-12 18:00:00', 2200000.00, 1100000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'da_huy', '2026-11-10 05:19:13'),
(26, 'HD-20261112-000088', 88, 5, NULL, '2026-11-13 08:00:00', '2026-11-14 18:00:00', 850000.00, 425000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-12 06:56:09'),
(27, 'HD-20261130-000089', 89, 5, NULL, '2027-01-01 08:00:00', '2027-01-02 18:00:00', 1400000.00, 700000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-30 07:41:14'),
(28, 'HD-20261130-000090', 90, 5, NULL, '2027-01-01 08:00:00', '2027-01-03 18:00:00', 2800000.00, 1400000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-30 07:41:57'),
(29, 'HD-20261130-000091', 91, 5, NULL, '2027-01-01 08:00:00', '2027-01-02 18:00:00', 1400000.00, 700000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-30 07:42:28'),
(30, 'HD-20261130-000092', 92, 5, NULL, '2027-01-05 08:00:00', '2027-01-06 18:00:00', 1400000.00, 700000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-11-30 07:42:50'),
(33, 'HD-20261209-000095', 95, 6, NULL, '2026-12-10 08:00:00', '2026-12-11 18:00:00', 1400000.00, 700000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-12-09 04:08:38'),
(34, 'HD-20261209-000096', 96, 6, NULL, '2026-12-10 08:00:00', '2026-12-11 18:00:00', 1400000.00, 700000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-12-09 04:21:50'),
(35, 'HD-20261209-000097', 97, 5, NULL, '2026-12-10 08:00:00', '2026-12-11 18:00:00', 1500000.00, 750000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'cho_ky', '2026-12-09 08:03:51'),
(36, 'HD-20261209-000098', 98, 5, NULL, '2026-12-09 08:00:00', '2026-12-11 18:00:00', 3000000.00, 1500000.00, 'Khách hàng có trách nhiệm bảo quản xe, sử dụng đúng mục đích và trả xe đúng thời hạn. Tiền cọc được ghi nhận theo xác nhận của khách hàng trên website; chủ xe kiểm tra và xác nhận đơn trước khi bàn giao xe.', 'hoan_tat', '2026-12-09 08:04:20');

-- --------------------------------------------------------

--
-- Table structure for table `lich_bao_duong`
--

CREATE TABLE `lich_bao_duong` (
  `id` int NOT NULL,
  `xe_id` int NOT NULL,
  `loai_bao_duong` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `mo_ta` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `ngay_bat_dau` datetime NOT NULL,
  `ngay_ket_thuc` datetime DEFAULT NULL,
  `chi_phi` decimal(12,2) NOT NULL DEFAULT '0.00',
  `trang_thai` enum('len_lich','dang_bao_duong','hoan_tat','da_huy') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'len_lich',
  `ngay_tao` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `lich_bao_duong`
--

INSERT INTO `lich_bao_duong` (`id`, `xe_id`, `loai_bao_duong`, `mo_ta`, `ngay_bat_dau`, `ngay_ket_thuc`, `chi_phi`, `trang_thai`, `ngay_tao`) VALUES
(5, 110, 'Kiem tra he thong dien', 'Kiem tra pin, den va he thong dieu khien.', '2026-11-10 08:00:00', '2026-12-10 17:15:09', 650000.00, 'hoan_tat', '2026-10-22 08:45:15'),
(6, 111, 'Bao duong tong quat', 'Kiem tra lop, phanh va he thong treo.', '2026-11-15 08:00:00', '2026-12-10 17:15:20', 900000.00, 'hoan_tat', '2026-10-22 08:45:15'),
(8, 136, 'Sửa chữa / khắc phục sự cố', '', '2026-11-10 12:18:00', '2026-11-10 12:23:53', 2000000.00, 'hoan_tat', '2026-11-10 05:18:43'),
(9, 136, 'Bảo dưỡng định kỳ', '', '2026-11-10 16:24:00', '2026-11-11 12:24:00', 0.00, 'len_lich', '2026-11-10 05:24:20'),
(10, 135, 'Kiểm tra lốp xe', '', '2026-11-10 12:25:00', '2026-11-11 12:25:00', 2000000.00, 'len_lich', '2026-11-10 05:26:15');

-- --------------------------------------------------------

--
-- Table structure for table `loai_xe`
--

CREATE TABLE `loai_xe` (
  `id` int NOT NULL,
  `ten_loai` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `ma_loai` varchar(30) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `mo_ta` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `trang_thai` enum('hoat_dong','ngung_hoat_dong') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'hoat_dong',
  `ngay_tao` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `loai_xe`
--

INSERT INTO `loai_xe` (`id`, `ten_loai`, `ma_loai`, `mo_ta`, `trang_thai`, `ngay_tao`) VALUES
(1, 'Ô tô du lịch', 'xe_du_lich', 'Các dòng ô tô phục vụ nhu cầu thuê xe', 'hoat_dong', '2026-10-16 14:54:12'),
(2, 'Xe điện', 'xe_dien', 'xe điện phục vụ nhu cầu thuê xe', 'hoat_dong', '2026-10-16 14:54:12');

-- --------------------------------------------------------

--
-- Table structure for table `phi_phat_sinh`
--

CREATE TABLE `phi_phat_sinh` (
  `id` int NOT NULL,
  `dat_xe_id` int NOT NULL,
  `nguoi_tao_id` int DEFAULT NULL,
  `loai_phi` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `mo_ta` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `so_tien` decimal(12,2) NOT NULL DEFAULT '0.00',
  `trang_thai` enum('chua_thanh_toan','da_thanh_toan','da_huy') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'chua_thanh_toan',
  `ngay_tao` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `phi_phat_sinh`
--

INSERT INTO `phi_phat_sinh` (`id`, `dat_xe_id`, `nguoi_tao_id`, `loai_phi`, `mo_ta`, `so_tien`, `trang_thai`, `ngay_tao`) VALUES
(1, 53, 2, 've_sinh', 'Phi ve sinh xe sau khi tra', 100000.00, 'da_thanh_toan', '2026-10-22 08:45:15'),
(2, 54, 2, 'qua_gio', 'Phi tra xe muon', 150000.00, 'chua_thanh_toan', '2026-10-22 08:45:15'),
(3, 55, 2, 'nhien_lieu', 'Chi phi bo sung nhien lieu', 120000.00, 'da_thanh_toan', '2026-10-22 08:45:15'),
(4, 57, 2, 'hu_hong', 'Phi xu ly vet tray nho tren xe', 300000.00, 'chua_thanh_toan', '2026-10-22 08:45:15');

-- --------------------------------------------------------

--
-- Table structure for table `tai_xe`
--

CREATE TABLE `tai_xe` (
  `id` int NOT NULL,
  `ma_tai_xe` varchar(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `ho_ten` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `gioi_tinh` enum('nam','nu','khac') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT 'khac',
  `ngay_sinh` date DEFAULT NULL,
  `so_dien_thoai` varchar(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `email` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `cccd` varchar(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `so_bang_lai` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `hang_bang` varchar(10) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `ngay_cap_bang` date DEFAULT NULL,
  `dia_chi` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `kinh_nghiem_nam` int UNSIGNED NOT NULL DEFAULT '0',
  `trang_thai` enum('san_sang','dang_chay','tam_nghi','ngung_hop_tac') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'san_sang',
  `ghi_chu` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `ngay_tao` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `ngay_cap_nhat` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `tai_xe`
--

INSERT INTO `tai_xe` (`id`, `ma_tai_xe`, `ho_ten`, `gioi_tinh`, `ngay_sinh`, `so_dien_thoai`, `email`, `cccd`, `so_bang_lai`, `hang_bang`, `ngay_cap_bang`, `dia_chi`, `kinh_nghiem_nam`, `trang_thai`, `ghi_chu`, `ngay_tao`, `ngay_cap_nhat`) VALUES
(1, 'TX001', 'Nguyễn Đại Thành', 'nam', '1990-05-12', '0912345678', 'daithanh@gmail.com', '084984123456', '790123456789', 'B', '2015-06-20', 'Vĩnh Long, Việt Nam', 10, 'san_sang', 'Có kinh nghiệm lái xe đường dài', '2026-12-09 10:34:31', '2026-12-09 10:35:52'),
(2, 'TX002', 'Trần Minh Tuấn', 'nam', '1988-09-23', '0987654321', 'minhtuan@gmail.com', '079203456789', '790123456790', 'D', '2013-04-15', 'Cần Thơ, Việt Nam', 12, 'san_sang', 'Có kinh nghiệm đưa đón khách', '2026-12-09 10:34:31', '2026-12-09 10:34:31'),
(3, 'TX003', 'Lê Quốc Bảo', 'nam', '1993-02-18', '0908123456', 'quocbao@gmail.com', '086193456789', '790123456791', 'D2', '2017-08-10', 'Sóc Trăng, Việt Nam', 8, 'dang_chay', 'Đang nhận lịch điều phối', '2026-12-09 10:34:31', '2026-12-09 10:39:27'),
(4, 'TX004', 'Phạm Văn Hùng', 'nam', '1985-11-05', '0934567890', 'vanhung@gmail.com', '089185456789', '790123456792', 'D', '2011-03-22', 'Đồng Tháp, Việt Nam', 15, 'san_sang', 'Có kinh nghiệm lái xe hợp đồng', '2026-12-09 10:34:31', '2026-12-09 10:34:31'),
(5, 'TX005', 'Võ Thành Đạt', 'nam', '1995-07-14', '0978123456', 'thanhdat@gmail.com', '084195456789', '790123456793', 'B', '2019-05-16', 'Vĩnh Long, Việt Nam', 6, 'san_sang', 'Thông thạo đường miền Tây', '2026-12-09 10:34:31', '2026-12-09 10:36:12'),
(6, 'TX006', 'Nguyễn Văn Phúc', 'nam', '1987-03-30', '0967123456', 'vanphuc@gmail.com', '092187456789', '790123456794', 'D', '2012-09-12', 'An Giang, Việt Nam', 13, 'tam_nghi', 'Tạm nghỉ theo lịch cá nhân', '2026-12-09 10:34:31', '2026-12-09 10:34:31'),
(7, 'TX007', 'Đặng Quốc Khánh', 'nam', '1992-12-08', '0945123456', 'quockhanh@gmail.com', '080192456789', '790123456795', 'D1', '2016-07-25', 'An Giang, Việt Nam', 9, 'san_sang', 'Có kinh nghiệm lái xe hợp đồng', '2026-12-09 10:34:31', '2026-12-09 10:39:19'),
(8, 'TX008', 'Bùi Thanh Tùng', 'nam', '1991-04-19', '0928123456', 'thanhtung@gmail.com', '083191456789', '790123456796', 'D', '2015-02-18', 'Cà Mau, Việt Nam', 10, 'san_sang', 'Đang được phân công chuyến xe', '2026-12-09 10:34:31', '2026-12-10 14:58:56'),
(9, 'TX009', 'Trương Minh Đức', 'nam', '1996-08-27', '0909123456', 'minhduc@gmail.com', '087196456789', '790123456797', 'B', '2020-10-14', 'Đồng Tháp, Việt Nam', 5, 'san_sang', 'Có kinh nghiệm phục vụ khách hàng', '2026-12-09 10:34:31', '2026-12-09 10:38:39'),
(10, 'TX010', 'Huỳnh Thanh Phong', 'nam', '1989-06-11', '0989123456', 'thanhphong@gmail.com', '086189456789', '790123456798', 'D', '2014-12-09', 'Vĩnh Long, Việt Nam', 11, 'dang_chay', 'Đã ngừng hợp tác', '2026-12-09 10:34:31', '2026-12-10 14:42:18');

-- --------------------------------------------------------

--
-- Table structure for table `thanh_toan`
--

CREATE TABLE `thanh_toan` (
  `id` int NOT NULL,
  `ma_giao_dich` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `dat_xe_id` int NOT NULL,
  `hop_dong_id` int DEFAULT NULL,
  `loai_thanh_toan` enum('dat_coc','thanh_toan_tien_thue','phu_phi','hoan_tien') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `phuong_thuc` enum('tien_mat','chuyen_khoan','vi_dien_tu') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'tien_mat',
  `so_tien` decimal(12,2) NOT NULL,
  `trang_thai` enum('cho_thanh_toan','thanh_cong','that_bai','da_hoan_tien','da_huy') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'cho_thanh_toan',
  `ma_tham_chieu` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `noi_dung_chuyen_khoan` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `ngay_thanh_toan` datetime DEFAULT NULL,
  `ghi_chu` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `ngay_tao` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `thanh_toan`
--

INSERT INTO `thanh_toan` (`id`, `ma_giao_dich`, `dat_xe_id`, `hop_dong_id`, `loai_thanh_toan`, `phuong_thuc`, `so_tien`, `trang_thai`, `ma_tham_chieu`, `noi_dung_chuyen_khoan`, `ngay_thanh_toan`, `ghi_chu`, `ngay_tao`) VALUES
(1, 'GD-SAMPLE-001', 53, 1, 'dat_coc', 'chuyen_khoan', 500000.00, 'thanh_cong', 'REF-SAMPLE-001', NULL, '2025-12-30 12:05:00', 'Thanh toan tien coc', '2026-10-22 08:45:15'),
(2, 'GD-SAMPLE-002', 53, 1, 'thanh_toan_tien_thue', 'tien_mat', 1000000.00, 'thanh_cong', 'REF-SAMPLE-002', NULL, '2025-12-31 08:00:00', 'Thanh toan tien thue xe', '2026-10-22 08:45:15'),
(3, 'GD-SAMPLE-003', 54, 2, 'dat_coc', 'vi_dien_tu', 400000.00, 'thanh_cong', 'REF-SAMPLE-003', NULL, '2025-12-30 14:05:00', 'Dat coc thue xe', '2026-10-22 08:45:15'),
(4, 'GD-SAMPLE-004', 54, 2, 'thanh_toan_tien_thue', 'chuyen_khoan', 800000.00, 'thanh_cong', 'REF-SAMPLE-004', NULL, '2025-12-31 08:00:00', 'Thanh toan tien thue', '2026-10-22 08:45:15'),
(5, 'GD-SAMPLE-005', 55, 3, 'dat_coc', 'tien_mat', 500000.00, 'thanh_cong', 'REF-SAMPLE-005', NULL, '2025-12-30 15:05:00', 'Dat coc hop dong', '2026-10-22 08:45:15'),
(6, 'GD-SAMPLE-006', 56, 4, 'thanh_toan_tien_thue', 'chuyen_khoan', 900000.00, 'thanh_cong', 'REF-SAMPLE-006', NULL, '2026-01-02 08:00:00', 'Thanh toan tien thue xe', '2026-10-22 08:45:15'),
(7, 'GD-SAMPLE-007', 57, 5, 'dat_coc', 'vi_dien_tu', 500000.00, 'thanh_cong', 'REF-SAMPLE-007', NULL, '2025-12-30 16:05:00', 'Dat coc thue xe', '2026-10-22 08:45:15'),
(9, 'TT261110012010458', 69, 6, 'dat_coc', 'chuyen_khoan', 1200000.00, 'cho_thanh_toan', NULL, 'COCVM69', NULL, 'Khách hàng cần chuyển khoản tiền cọc qua mã QR KienlongBank.', '2026-11-10 01:20:10'),
(10, 'TT261110013811756', 70, 8, 'dat_coc', 'chuyen_khoan', 850000.00, 'cho_thanh_toan', NULL, 'COCVM70', NULL, 'Khách hàng cần chuyển khoản tiền cọc qua mã QR KienlongBank.', '2026-11-10 01:38:11'),
(11, 'TT261110014246510', 71, 9, 'dat_coc', 'chuyen_khoan', 700000.00, 'cho_thanh_toan', NULL, 'COCVM71', NULL, 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.', '2026-11-10 01:42:46'),
(12, 'TT261110014831886', 72, 10, 'dat_coc', 'chuyen_khoan', 950000.00, 'thanh_cong', NULL, NULL, '2026-11-10 08:48:35', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-10 01:48:31'),
(13, 'TT261110015754612', 73, 11, 'dat_coc', 'chuyen_khoan', 750000.00, 'thanh_cong', NULL, NULL, '2026-11-10 08:57:58', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 01:57:54'),
(14, 'TT261110015815665', 74, 12, 'dat_coc', 'chuyen_khoan', 3400000.00, 'cho_thanh_toan', NULL, 'COCVM74', NULL, 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.', '2026-11-10 01:58:15'),
(15, 'TT261110015842972', 75, 13, 'dat_coc', 'chuyen_khoan', 425000.00, 'cho_thanh_toan', NULL, 'COCVM75', NULL, 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.', '2026-11-10 01:58:42'),
(16, 'TT261110020003997', 76, 14, 'dat_coc', 'chuyen_khoan', 600000.00, 'da_huy', NULL, 'COCVM76', NULL, 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.', '2026-11-10 02:00:03'),
(17, 'TT261110020048807', 77, 15, 'dat_coc', 'chuyen_khoan', 600000.00, 'da_huy', NULL, NULL, NULL, 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.', '2026-11-10 02:00:48'),
(18, 'TT261110020121494', 78, 16, 'dat_coc', 'chuyen_khoan', 600000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:01:28', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 02:01:21'),
(19, 'TT261110020146868', 79, 17, 'dat_coc', 'chuyen_khoan', 3825000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:02:00', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 02:01:46'),
(20, 'TT261110021216722', 80, 18, 'dat_coc', 'chuyen_khoan', 700000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:12:21', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-10 02:12:16'),
(21, 'TT261110021646945', 81, 19, 'dat_coc', 'chuyen_khoan', 1050000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:16:50', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 02:16:46'),
(22, 'TT261110021707677', 82, 20, 'dat_coc', 'chuyen_khoan', 1050000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:17:10', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 02:17:07'),
(23, 'TT261110021936638', 83, 21, 'dat_coc', 'chuyen_khoan', 850000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:19:40', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-10 02:19:36'),
(24, 'TT261110023456393', 84, 22, 'dat_coc', 'chuyen_khoan', 1050000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:35:00', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 02:34:56'),
(25, 'TT261110025732712', 85, 23, 'dat_coc', 'chuyen_khoan', 3300000.00, 'thanh_cong', NULL, NULL, '2026-11-10 09:57:36', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 02:57:32'),
(26, 'TT261110030647536', 86, 24, 'dat_coc', 'chuyen_khoan', 1100000.00, 'thanh_cong', NULL, NULL, '2026-11-10 10:06:51', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 03:06:47'),
(27, 'TT261110051913866', 87, 25, 'dat_coc', 'chuyen_khoan', 1100000.00, 'thanh_cong', NULL, 'COCVM87', '2026-11-10 12:19:19', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.\nKhách hủy đơn: mất cọc theo chính sách.', '2026-11-10 05:19:13'),
(28, 'TT261112065609697', 88, 26, 'dat_coc', 'chuyen_khoan', 425000.00, 'thanh_cong', NULL, 'COCVM88', '2026-11-12 13:56:40', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-12 06:56:09'),
(29, 'TT261130074114315', 89, 27, 'dat_coc', 'chuyen_khoan', 700000.00, 'thanh_cong', NULL, 'COCVM89', '2026-11-30 14:41:18', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-30 07:41:14'),
(30, 'TT261130074157544', 90, 28, 'dat_coc', 'chuyen_khoan', 1400000.00, 'thanh_cong', NULL, 'COCVM90', '2026-11-30 14:42:01', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-30 07:41:57'),
(31, 'TT261130074228513', 91, 29, 'dat_coc', 'chuyen_khoan', 700000.00, 'thanh_cong', NULL, 'COCVM91', '2026-11-30 14:42:31', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-30 07:42:28'),
(32, 'TT261130074250498', 92, 30, 'dat_coc', 'chuyen_khoan', 700000.00, 'thanh_cong', NULL, 'COCVM92', '2026-11-30 14:42:54', 'Khách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-11-30 07:42:50'),
(35, 'TT261209040838722', 95, 33, 'dat_coc', 'chuyen_khoan', 700000.00, 'thanh_cong', NULL, 'COCVM95', '2026-12-09 11:08:45', 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.\nKhách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-12-09 04:08:38'),
(36, 'TT261209042150429', 96, 34, 'dat_coc', 'chuyen_khoan', 700000.00, 'thanh_cong', NULL, 'COCVM96', '2026-12-09 11:21:53', 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.\nKhách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-12-09 04:21:50'),
(37, 'TT261209080351997', 97, 35, 'dat_coc', 'chuyen_khoan', 750000.00, 'thanh_cong', NULL, 'COCVM97', '2026-12-09 15:03:58', 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.\nKhách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-12-09 08:03:51'),
(38, 'TT261209080420728', 98, 36, 'dat_coc', 'chuyen_khoan', 1500000.00, 'thanh_cong', NULL, 'COCVM98', '2026-12-09 15:04:25', 'Khách hàng cần chuyển khoản tiền cọc qua mã QR.\nKhách hàng tự xác nhận đã chuyển khoản. Cần đối soát ngân hàng.', '2026-12-09 08:04:20'),
(39, 'TT261210103108796', 98, 36, 'thanh_toan_tien_thue', 'chuyen_khoan', 1500000.00, 'thanh_cong', NULL, 'THANHTOAN HD-20261209-000098 TT261210103108796', '2026-12-10 10:31:13', 'Đồng bộ từ giao dịch QR của hợp đồng HD-20261209-000098.', '2026-12-10 10:31:13');

-- --------------------------------------------------------

--
-- Table structure for table `thanh_toan_qr`
--

CREATE TABLE `thanh_toan_qr` (
  `id` int NOT NULL,
  `hop_dong_id` int NOT NULL,
  `ma_giao_dich` varchar(60) NOT NULL,
  `so_tien` decimal(15,2) NOT NULL DEFAULT '0.00',
  `phuong_thuc` varchar(50) DEFAULT 'Chuyen khoan QR',
  `trang_thai` enum('cho_thanh_toan','da_thanh_toan','da_huy') DEFAULT 'cho_thanh_toan',
  `noi_dung_chuyen_khoan` varchar(255) NOT NULL,
  `ngay_tao` datetime DEFAULT CURRENT_TIMESTAMP,
  `ngay_thanh_toan` datetime DEFAULT NULL,
  `ghi_chu` text
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Dumping data for table `thanh_toan_qr`
--

INSERT INTO `thanh_toan_qr` (`id`, `hop_dong_id`, `ma_giao_dich`, `so_tien`, `phuong_thuc`, `trang_thai`, `noi_dung_chuyen_khoan`, `ngay_tao`, `ngay_thanh_toan`, `ghi_chu`) VALUES
(1, 36, 'TT261210103108796', 1500000.00, 'Chuyen khoan QR', 'da_thanh_toan', 'THANHTOAN HD-20261209-000098 TT261210103108796', '2026-12-10 17:31:08', '2026-12-10 10:31:13', NULL);

-- --------------------------------------------------------

--
-- Table structure for table `thong_tin_nguoi_dung`
--

CREATE TABLE `thong_tin_nguoi_dung` (
  `id` int NOT NULL,
  `user_id` int NOT NULL,
  `ho_ten` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `so_dien_thoai` varchar(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `dia_chi` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `cccd` varchar(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `so_bang_lai` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `anh_dai_dien` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `ngay_cap_nhat` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `thong_tin_nguoi_dung`
--

INSERT INTO `thong_tin_nguoi_dung` (`id`, `user_id`, `ho_ten`, `so_dien_thoai`, `dia_chi`, `cccd`, `so_bang_lai`, `anh_dai_dien`, `ngay_cap_nhat`) VALUES
(1, 1, 'Nguyen Van An', '0900000001', 'Tra Vinh', 'SAMPLE-CCCD-0001', 'SAMPLE-BL-0001', NULL, '2026-10-22 08:45:15'),
(2, 4, 'Thu Lan', '0900000004', 'Vinh Long', 'SAMPLE-CCCD-0004', 'SAMPLE-BL-0004', 'profiles/4_96ed7ace54625d731fac5ca6.png', '2026-11-04 16:31:51'),
(3, 5, 'team MP', '0900000005', 'Trà Vinh', '084205075843', '084205876789', 'profiles/5_8991b7eec5ae5c60161fd079.jpg', '2026-11-10 03:39:22'),
(4, 6, 'Huỳnh Văn Mới', '0900000006', 'Trà Vinh', '084204004678', '9977975455345', 'profiles/6_d302a0e36063db9d5281a9f1.png', '2026-12-09 03:57:15'),
(5, 7, 'Vo Thanh Dat', '0900000007', 'Dong Thap', 'SAMPLE-CCCD-0007', 'SAMPLE-BL-0007', NULL, '2026-10-22 08:45:15'),
(7, 101, 'Do Minh Khoa', '0900000009', 'Vinh Long', 'SAMPLE-CCCD-0009', 'SAMPLE-BL-0009', NULL, '2026-10-22 08:45:15'),
(15, 2, 'Huỳnh Văn Mới', '0967456323', 'ấp Con Lọp, xã Long Hiệp, Tỉnh Vĩnh Long', '084205003823', '9977975455345', 'profiles/2_3b75fa207b94f804583eb42b.png', '2026-10-29 07:18:31'),
(39, 107, 'HUỲNH', '096189653', 'ấp ba trạch, xã Long Hiệp, tỉnh Vĩnh Long', '097536762890', '7726637827723', 'profiles/107_73d57729d264bae071f63c89.jpg', '2026-11-10 08:59:37');

-- --------------------------------------------------------

--
-- Table structure for table `users`
--

CREATE TABLE `users` (
  `id` int NOT NULL,
  `email` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `so_dien_thoai` varchar(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `password` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `role` enum('admin','chu_xe','khach_hang') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `google_id` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `created_at` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `users`
--

INSERT INTO `users` (`id`, `email`, `so_dien_thoai`, `password`, `role`, `google_id`, `created_at`) VALUES
(1, 'khach@gmail.com', NULL, '$2y$10$UInoAxHc0KNS7PpAQVzDau9IB04nbCpzIK1nJrM2AHlZh1ff6VfUm', 'khach_hang', NULL, '2025-12-28 08:46:33'),
(2, 'admin@gmail.com', NULL, '$2y$10$NaokZItxhvt75i6wzXSPdOABBWFcNeOBHOy74umaybjhuLYNHYLxe', 'admin', NULL, '2025-12-28 09:49:30'),
(3, 'chuxe@gmail.com', NULL, '$2y$10$VCQQ5E8L0lcoX5lED0h8EeeabcrmFvF90pKX.fNtphFrmolT7Fowa', 'chu_xe', NULL, '2025-12-28 09:53:13'),
(4, 'khachhang@gmail.com', NULL, '$2y$10$A.bCj5HfcGz/Iv6gB2xzQuDIQ8uY3.leLEXe5L7xh7ugmJL8zg2ae', 'khach_hang', NULL, '2025-12-28 17:18:29'),
(5, 'ttmp0603@gmail.com', NULL, '$2y$10$RukHJArOug/rqMDBv6to3OXUDrSOfc90tyxj3tVzvtjQEE8VWzbnW', 'khach_hang', '103617680520850518496', '2026-10-08 03:11:37'),
(6, 'ttmp0605@gmail.com', NULL, '$2y$10$Nmmi2SyH.6JiqZFOEHM4JO61Y2OD0k/uoWjvEkdr77I.d2P.OSSLe', 'khach_hang', '112655726591395867327', '2026-10-08 03:12:36'),
(7, 'khach3@gmail.com', NULL, '$2y$10$f4PCtz3BFuvcM4IJC7RGQ.AxJkIVoE4DRYMfRJDJEmpDj2L2O5h1W', 'khach_hang', NULL, '2026-10-08 07:01:30'),
(101, 'khach23@gmail.com', NULL, '$2y$10$ZfGrnyTbdhcJ7VpI34F5.OpAPiEyK1bDKwcg7O.E8gb5wjmtfOz22', 'khach_hang', NULL, '2026-10-22 08:33:50'),
(103, NULL, '0961909748', '$2y$10$GUJQq7UtZ8hmbwROcTjCluQRyDB7ketZEx9O8rA3p1RrQNkeRNKR2', 'khach_hang', NULL, '2026-11-04 08:22:41'),
(104, 'khachhang1@gmail.com', NULL, '$2y$10$ILn3ciI9qM7ydS12ZybrS.ywcLfL.8ZrmIIPA8932NJDZYgu7TJee', 'khach_hang', NULL, '2026-11-04 08:25:23'),
(105, 'khachhang2@gmail.com', NULL, '$2y$10$e3P6kpp2z4M4spjuQgvi/ueTOpsmjlGXc14cL435/TIfOPKbYENX.', 'khach_hang', NULL, '2026-11-04 08:26:37'),
(106, 'khachhang3@gmail.com', NULL, '$2y$10$LRBnYKOb4Z12VCPvERdKbOxibNbCj4ixHy9GQ8KyMi6B8NhbJtI4K', 'khach_hang', NULL, '2026-11-04 08:28:07'),
(107, 'ttmp0602@gmail.com', NULL, '$2y$10$NCru1.Zc7NhLNM8UB6npiulL6j.mt8oIbkkM162gD0Qk/UmGEHgna', 'chu_xe', '104825866471409610424', '2026-11-05 07:36:32');

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_kiem_tra_dong_bo`
-- (See below for the actual view)
--
CREATE TABLE `v_kiem_tra_dong_bo` (
`dat_xe_id` int
,`van_de` varchar(49)
);

-- --------------------------------------------------------

--
-- Table structure for table `xe`
--

CREATE TABLE `xe` (
  `id` int NOT NULL,
  `chu_xe_id` int DEFAULT NULL,
  `thanh_pho` varchar(100) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `loai_xe_id` int NOT NULL,
  `ten_xe` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `gia_thue` decimal(12,2) NOT NULL DEFAULT '0.00',
  `hinh_anh` varchar(255) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `so_luong` int NOT NULL DEFAULT '0',
  `mo_ta` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `hop_so` varchar(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `so_cho` int DEFAULT NULL,
  `thong_tin_phu` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `trang_thai` varchar(30) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'san_sang',
  `ngay_tao` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `xe`
--

INSERT INTO `xe` (`id`, `chu_xe_id`, `thanh_pho`, `loai_xe_id`, `ten_xe`, `gia_thue`, `hinh_anh`, `so_luong`, `mo_ta`, `hop_so`, `so_cho`, `thong_tin_phu`, `trang_thai`, `ngay_tao`) VALUES
(1, 3, 'TP. Ho Chi Minh', 1, 'Toyota Camry 2024', 1500000.00, 'camry.jpg', 2, 'Xe 4 chỗ, tiết kiệm nhiên liệu.', 'tu-dong', 4, 'Động cơ 2.5L, Màu: Trắng/Đen/Xám, An toàn 5 sao, nội thất da', 'san_sang', '2026-10-22 01:02:56'),
(2, 3, 'Ha Noi', 1, 'Honda CR-V 2024', 1800000.00, 'CR-V 2021.jpg', 10, 'Xe 7 cho, SUV cao cap.', 'tu-dong', 7, 'Dong co 1.5L Turbo, Honda Sensing', 'san_sang', '2026-10-22 01:02:56'),
(3, 3, 'Can Tho', 1, 'Ford Everest 2024', 2000000.00, 'ford.jpg', 10, 'Xe 7 chỗ, mạnh mẽ, địa hình.', 'tu-dong', 7, 'Diesel 2.0L, 4WD, cảnh báo va chạm', 'san_sang', '2026-10-22 01:02:56'),
(4, 3, 'Da Nang', 1, 'Mazda CX-5 2024', 1700000.00, 'Mazda.webp', 10, 'Xe 7 chỗ, sang trọng.', 'tu-dong', 7, 'SkyActiv 2.5L, i-Activsense, ghế chỉnh điện', 'san_sang', '2026-10-22 01:02:56'),
(5, 3, 'Dong Nai', 1, 'Hyundai SantaFe 2024', 1900000.00, 'santafe.jpg', 10, 'Xe 7 chỗ, hiện đại, rộng rãi.', 'tu-dong', 7, 'Động cơ 2.5L, cửa sổ trời toàn cảnh', 'san_sang', '2026-10-22 01:02:56'),
(6, 3, 'Tay Ninh', 1, 'Toyota Vios 2024', 800000.00, 'vios 2024.png', 10, 'Xe 4 chỗ, tiết kiệm chi phí.', 'tu-dong', 4, 'Động cơ 1.5L, ABS+EBD, Bluetooth', 'san_sang', '2026-10-22 01:02:56'),
(7, 3, 'Vinh Long', 1, 'Mitsubishi Xpander 2024', 750000.00, 'Xpander 2024.jpg', 10, 'Xe 7 chỗ, gia đình.', 'so-san', 7, 'Động cơ 1.5L, ghế da, màn hình 7 inch', 'san_sang', '2026-10-22 01:02:56'),
(8, 3, 'An Giang', 1, 'Honda City 2024', 750000.00, 'city 2024.jpg', 10, 'Xe 4 chỗ, gọn nhẹ.', 'tu-dong', 4, 'Động cơ 1.5L, điều hòa tự động', 'san_sang', '2026-10-22 01:02:56'),
(9, 3, 'Dak Lak', 1, 'Kia Sorento 2024', 2100000.00, 'sorento 2024.webp', 10, 'Xe 7 chỗ, cao cấp.', 'tu-dong', 7, 'Động cơ 2.5L, ghế sưởi, cửa sổ trời', 'san_sang', '2026-10-22 01:02:56'),
(10, 3, 'Lam Dong', 1, 'Honda Civic 2025', 1300000.00, 'Civic 2025.jpg', 10, 'Xe 4 chỗ, thể thao.', 'tu-dong', 4, 'Động cơ 2.0L, ghế da, điều hòa tự động', 'san_sang', '2026-10-22 01:02:56'),
(11, 3, 'TP. Ho Chi Minh', 1, 'Hyundai Tucson 2024', 1600000.00, 'tucson.webp', 10, 'Xe 7 chỗ, đa năng.', 'tu-dong', 7, 'Động cơ 2.0L, màn hình 10 inch, an toàn 5 sao', 'san_sang', '2026-10-22 01:02:56'),
(12, 3, 'Vinh Long', 1, 'Toyota Innova 2024', 1400000.00, 'innova 2024.jpg', 10, 'Xe 7 chỗ, phổ biến, bền bỉ.', 'tu-dong', 7, 'Động cơ 2.0L, điều hòa 2 vùng', 'san_sang', '2026-10-22 01:02:56'),
(101, 3, 'Vinh Long', 2, 'VinFast VF 3', 500000.00, 'vinfast-vf3.jpg', 10, 'O to dien mini, 4 cho.', 'tu-dong', 4, 'O to dien mini', 'san_sang', '2026-10-22 01:02:56'),
(102, 3, 'TP. Ho Chi Minh', 2, 'VinFast VF 5', 700000.00, 'vinfast-vf5.jpg', 10, 'SUV dien do thi, 5 cho.', 'tu-dong', 4, 'SUV dien do thi', 'san_sang', '2026-10-22 01:02:56'),
(103, 3, 'Can Tho', 2, 'VinFast VF 6', 900000.00, 'vinfast-vf6.jpg', 10, 'SUV dien hien dai, 5 cho.', 'tu-dong', 4, 'SUV dien', 'san_sang', '2026-10-22 01:02:56'),
(104, 3, 'Ha Noi', 2, 'VinFast VF 7', 1200000.00, 'vinfast-vf7.jpg', 10, 'SUV dien the thao, 5 cho.', 'tu-dong', 4, 'SUV dien the thao', 'san_sang', '2026-10-22 01:02:56'),
(105, 3, 'Da Nang', 2, 'VinFast VF 8', 1500000.00, 'vinfast-vf8.jpg', 10, 'SUV dien cao cap, 5 cho.', 'tu-dong', 4, 'SUV dien cao cap', 'san_sang', '2026-10-22 01:02:56'),
(106, 3, 'Dong Nai', 2, 'VinFast VF 9', 2000000.00, 'vinfast-vf9.jpg', 10, 'SUV dien rong rai, 7 cho.', 'tu-dong', 7, 'SUV dien 7 cho', 'san_sang', '2026-10-22 01:02:56'),
(107, 3, 'Tay Ninh', 2, 'VinFast VF e34', 800000.00, 'vinfast-vfe34.jpg', 10, 'O to dien phuc vu di chuyen hang ngay.', 'tu-dong', 4, 'O to dien', 'san_sang', '2026-10-22 01:02:56'),
(108, 3, 'An Giang', 2, 'BYD Dolphin', 900000.00, 'byd-dolphin.jpg', 10, 'Hatchback dien nho gon, 5 cho.', 'tu-dong', 4, 'Hatchback dien', 'san_sang', '2026-10-22 01:02:56'),
(109, 3, 'Dak Lak', 2, 'BYD Atto 3', 1100000.00, 'byd-atto3.jpg', 10, 'SUV dien, 5 cho.', 'tu-dong', 4, 'SUV dien', 'san_sang', '2026-10-22 01:02:56'),
(110, 3, 'Lam Dong', 2, 'BYD Seal', 1500000.00, 'byd-seal.jpg', 10, 'Sedan dien hien dai, 5 cho.', 'tu-dong', 4, 'Sedan dien', 'san_sang', '2026-10-22 01:02:56'),
(111, 3, 'Ha Noi', 2, 'Hyundai IONIQ 5', 1800000.00, 'hyundai-ioniq5.jpg', 10, 'SUV dien, 5 cho.', 'tu-dong', 4, 'SUV dien', 'san_sang', '2026-10-22 01:02:56'),
(112, 3, 'TP. Ho Chi Minh', 2, 'Tesla Model 3', 2000000.00, 'tesla-model3.jpg', 10, 'Sedan dien hien dai, 5 cho.', 'tu-dong', 4, 'Sedan dien', 'san_sang', '2026-10-22 01:02:56'),
(113, 3, 'TP. Ho Chi Minh', 1, 'Toyota Corolla Altis 2025', 1100000.00, 'corolla-altis-2025.jpg', 10, 'Sedan 5 cho, phu hop di lai va cong tac.', 'tu-dong', 4, 'Dong co 1.8L, dieu hoa tu dong', 'san_sang', '2026-10-22 09:09:25'),
(114, 3, 'Ha Noi', 1, 'Toyota Fortuner 2025', 1800000.00, 'fortuner-2025.jpg', 10, 'SUV 7 cho, phu hop di du lich gia dinh.', 'tu-dong', 7, 'Dong co diesel, gam cao', 'san_sang', '2026-10-22 09:09:25'),
(115, 3, 'Can Tho', 1, 'Honda HR-V 2025', 1200000.00, 'honda-hrv-2025.jpg', 10, 'SUV co nho, hien dai va tiet kiem.', 'tu-dong', 4, 'Camera lui, can bang dien tu', 'san_sang', '2026-10-22 09:09:25'),
(116, 3, 'Da Nang', 1, 'Mazda 3 2025', 1000000.00, 'mazda-3-2025.jpg', 10, 'Sedan phong cach the thao, 5 cho.', 'tu-dong', 4, 'Man hinh trung tam, ghe boc da', 'san_sang', '2026-10-22 09:09:25'),
(117, 3, 'Vinh Long', 1, 'Kia Seltos 2025', 1100000.00, 'kia-seltos-2025.jpg', 10, 'SUV do thi rong rai, phu hop gia dinh.', 'tu-dong', 4, 'Camera lui, dieu hoa tu dong', 'san_sang', '2026-10-22 09:09:25'),
(118, 3, 'Dong Nai', 1, 'Hyundai Accent 2025', 800000.00, 'hyundai-accent-2025.jpg', 10, 'Sedan tiet kiem, phu hop di chuyen hang ngay.', 'tu-dong', 4, 'Ket noi dien thoai, camera lui', 'san_sang', '2026-10-22 09:09:25'),
(119, 3, 'Tay Ninh', 1, 'Mitsubishi Xforce 2025', 1200000.00, 'mitsubishi-xforce-2025.jpg', 10, 'SUV gam cao, khoang lai thoai mai.', 'tu-dong', 4, 'Camera lui, he thong an toan', 'san_sang', '2026-10-22 09:09:25'),
(120, 3, 'An Giang', 1, 'Kia Carnival 2025', 2500000.00, 'kia-carnival-2025.jpg', 10, 'MPV rong rai, thich hop cho nhom va gia dinh.', 'tu-dong', 7, 'Ghe da, khoang hanh ly rong', 'san_sang', '2026-10-22 09:09:25'),
(121, 3, 'Dak Lak', 1, 'Ford Territory 2025', 1300000.00, 'ford-territory-2025.jpg', 10, 'SUV 5 cho, thiet ke hien dai.', 'tu-dong', 4, 'Man hinh lon, camera lui', 'san_sang', '2026-10-22 09:09:25'),
(122, 3, 'Lam Dong', 1, 'Suzuki XL7 2025', 950000.00, 'suzuki-xl7-2025.jpg', 10, 'Xe 7 cho phu hop cho chuyen di gia dinh.', 'tu-dong', 7, 'Ghe gap linh hoat, tiet kiem nhien lieu', 'san_sang', '2026-10-22 09:09:25'),
(123, 3, 'TP. Ho Chi Minh', 1, 'Nissan Almera 2025', 850000.00, 'nissan-almera-2025.jpg', 10, 'Sedan 5 cho, nho gon va de lai.', 'tu-dong', 4, 'Camera lui, dieu hoa', 'dang_thue', '2026-10-22 09:09:25'),
(124, 3, 'Ha Noi', 1, 'Toyota Corolla Cross 2025', 1400000.00, 'corolla-cross-2025.jpg', 10, 'SUV 5 cho phu hop di pho va du lich.', 'tu-dong', 4, 'Camera lui, he thong ho tro lai xe', 'san_sang', '2026-10-22 09:09:25'),
(125, 3, 'Vinh Long', 2, 'VinFast VF 3 Plus', 550000.00, 'vinfast-vf3-plus.jpg', 10, 'O to dien mini phu hop di chuyen trong pho.', 'tu-dong', 4, 'Xe dien mini, sac dien', 'san_sang', '2026-10-22 09:09:25'),
(126, 3, 'TP. Ho Chi Minh', 2, 'VinFast VF 5 Plus', 750000.00, 'vinfast-vf5-plus.jpg', 10, 'SUV dien co nho, phu hop di lai hang ngay.', 'tu-dong', 4, 'Dong co dien, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(127, 3, 'Ha Noi', 2, 'VinFast VF 6 Plus', 950000.00, 'vinfast-vf6-plus.jpg', 10, 'SUV dien 5 cho voi khoang noi that hien dai.', 'tu-dong', 4, 'Man hinh trung tam, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(128, 3, 'Da Nang', 2, 'VinFast VF 7 Plus', 1300000.00, 'vinfast-vf7-plus.jpg', 10, 'SUV dien thiet ke the thao.', 'tu-dong', 4, 'He thong ho tro lai xe, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(129, 3, 'Can Tho', 2, 'VinFast VF 8 Plus', 1600000.00, 'vinfast-vf8-plus.jpg', 10, 'SUV dien phu hop cho chuyen di xa.', 'tu-dong', 4, 'Khoang hanh khach rong, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(130, 3, 'Dong Nai', 2, 'VinFast VF 9 Plus', 2200000.00, 'vinfast-vf9-plus.jpg', 10, 'SUV dien co lon cho gia dinh.', 'tu-dong', 7, 'Ba hang ghe, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(131, 3, 'Tay Ninh', 2, 'BYD Atto 3 Premium', 1200000.00, 'byd-atto3-premium.jpg', 10, 'SUV dien 5 cho, thiet ke hien dai.', 'tu-dong', 4, 'Pin dien, man hinh trung tam', 'san_sang', '2026-10-22 09:09:25'),
(132, 3, 'An Giang', 2, 'BYD Dolphin Premium', 950000.00, 'byd-dolphin-premium.jpg', 10, 'Hatchback dien nho gon cho do thi.', 'tu-dong', 4, 'Khoang cabin gon, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(133, 3, 'Dak Lak', 2, 'BYD Seal Premium', 1700000.00, 'byd-seal-premium.jpg', 10, 'Sedan dien hien dai, thiet ke khi dong hoc.', 'tu-dong', 4, 'Dong co dien, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(134, 3, 'Lam Dong', 2, 'Hyundai IONIQ 5 Premium', 1900000.00, 'ioniq5-premium.jpg', 10, 'SUV dien voi khoang noi that rong rai.', 'tu-dong', 4, 'Ho tro sac, man hinh kep', 'san_sang', '2026-10-22 09:09:25'),
(135, 3, 'TP. Ho Chi Minh', 2, 'Tesla Model Y', 2100000.00, 'tesla-model-y.jpg', 10, 'SUV dien phu hop cho gia dinh.', 'tu-dong', 4, 'Man hinh trung tam, ho tro sac', 'san_sang', '2026-10-22 09:09:25'),
(136, 3, 'Ha Noi', 2, 'Tesla Model 3 Long Range', 2200000.00, 'tesla-model-3-long-range.jpg', 10, 'Sedan dien hien dai, phu hop di chuyen hang ngay.', 'tu-dong', 4, 'Dong co dien, ho tro sac', 'san_sang', '2026-10-22 09:09:25');

-- --------------------------------------------------------

--
-- Table structure for table `yeu_cau_giao_xe`
--

CREATE TABLE `yeu_cau_giao_xe` (
  `id` int NOT NULL,
  `dat_xe_id` int NOT NULL,
  `khach_hang_id` int NOT NULL,
  `xe_id` int NOT NULL,
  `tai_xe_id` int DEFAULT NULL,
  `dia_chi_giao` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `ngay_giao` date NOT NULL,
  `gio_giao` time NOT NULL,
  `so_dien_thoai` varchar(20) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL,
  `ghi_chu` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `vi_do` decimal(10,7) DEFAULT NULL,
  `kinh_do` decimal(10,7) DEFAULT NULL,
  `khoang_cach_km` decimal(10,2) DEFAULT NULL,
  `phi_giao` decimal(12,2) NOT NULL DEFAULT '0.00',
  `trang_thai` enum('cho_xac_nhan','da_xac_nhan','dang_giao','da_giao','tu_choi','da_huy') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'cho_xac_nhan',
  `ly_do_tu_choi` text CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `ngay_tao` timestamp NULL DEFAULT CURRENT_TIMESTAMP,
  `ngay_cap_nhat` timestamp NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Dumping data for table `yeu_cau_giao_xe`
--

INSERT INTO `yeu_cau_giao_xe` (`id`, `dat_xe_id`, `khach_hang_id`, `xe_id`, `tai_xe_id`, `dia_chi_giao`, `ngay_giao`, `gio_giao`, `so_dien_thoai`, `ghi_chu`, `vi_do`, `kinh_do`, `khoang_cach_km`, `phi_giao`, `trang_thai`, `ly_do_tu_choi`, `ngay_tao`, `ngay_cap_nhat`) VALUES
(1, 85, 5, 136, NULL, 'trà vinh', '2026-11-12', '00:30:00', '0900000005', 'gọi trước', NULL, NULL, NULL, 0.00, 'cho_xac_nhan', NULL, '2026-11-10 03:30:28', '2026-11-10 03:30:28'),
(2, 80, 5, 124, NULL, 'Phường Hòa Thuận, Tỉnh Vĩnh Long, Việt Nam', '2026-11-11', '13:01:00', '0900000005', '', 9.9265533, 106.3457099, 0.90, 0.00, 'cho_xac_nhan', NULL, '2026-11-10 05:02:25', '2026-11-10 05:02:25');

--
-- Indexes for dumped tables
--

--
-- Indexes for table `bien_ban_ban_giao`
--
ALTER TABLE `bien_ban_ban_giao`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uk_ma_bien_ban` (`ma_bien_ban`),
  ADD KEY `idx_bienban_datxe` (`dat_xe_id`),
  ADD KEY `idx_bienban_loai` (`loai_bien_ban`),
  ADD KEY `fk_bienban_nguoi_thuc_hien` (`nguoi_thuc_hien_id`);

--
-- Indexes for table `cai_dat_he_thong`
--
ALTER TABLE `cai_dat_he_thong`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `ten_cai_dat` (`ten_cai_dat`),
  ADD KEY `fk_caidat_users` (`nguoi_cap_nhat_id`);

--
-- Indexes for table `chi_tiet_chuyen_co_tai_xe`
--
ALTER TABLE `chi_tiet_chuyen_co_tai_xe`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_chi_tiet_chuyen_dat_xe` (`dat_xe_id`);

--
-- Indexes for table `danh_gia`
--
ALTER TABLE `danh_gia`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_danh_gia_dat_xe` (`dat_xe_id`),
  ADD KEY `idx_danh_gia_user` (`user_id`),
  ADD KEY `idx_danh_gia_xe` (`xe_id`),
  ADD KEY `idx_danh_gia_trang_thai` (`trang_thai`),
  ADD KEY `idx_danh_gia_ngay` (`ngay_tao`),
  ADD KEY `fk_danhgia_datxe_chitiet` (`dat_xe_id`,`user_id`,`xe_id`);

--
-- Indexes for table `dat_xe`
--
ALTER TABLE `dat_xe`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_datxe_khach_xe` (`id`,`khach_hang_id`,`xe_id`),
  ADD KEY `idx_datxe_chuxe` (`chu_xe_id`),
  ADD KEY `idx_datxe_xe` (`xe_id`),
  ADD KEY `idx_datxe_khach` (`khach_hang_id`),
  ADD KEY `idx_datxe_thoigian` (`ngay_thue`,`ngay_tra`),
  ADD KEY `idx_datxe_taixe` (`tai_xe_id`);

--
-- Indexes for table `hop_dong_thue_xe`
--
ALTER TABLE `hop_dong_thue_xe`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uk_hopdong_ma` (`ma_hop_dong`),
  ADD UNIQUE KEY `uk_hopdong_datxe` (`dat_xe_id`),
  ADD KEY `idx_hopdong_nguoi_tao` (`nguoi_tao_id`);

--
-- Indexes for table `lich_bao_duong`
--
ALTER TABLE `lich_bao_duong`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_baoduong_xe` (`xe_id`),
  ADD KEY `idx_baoduong_thoigian` (`ngay_bat_dau`,`ngay_ket_thuc`);

--
-- Indexes for table `loai_xe`
--
ALTER TABLE `loai_xe`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uk_loaixe_ten` (`ten_loai`),
  ADD UNIQUE KEY `uk_loaixe_ma` (`ma_loai`);

--
-- Indexes for table `phi_phat_sinh`
--
ALTER TABLE `phi_phat_sinh`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_phi_datxe` (`dat_xe_id`),
  ADD KEY `idx_phi_nguoi_tao` (`nguoi_tao_id`);

--
-- Indexes for table `tai_xe`
--
ALTER TABLE `tai_xe`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uk_taixe_ma` (`ma_tai_xe`),
  ADD UNIQUE KEY `uk_taixe_sdt` (`so_dien_thoai`),
  ADD UNIQUE KEY `uk_taixe_email` (`email`),
  ADD UNIQUE KEY `uk_taixe_cccd` (`cccd`),
  ADD UNIQUE KEY `uk_taixe_banglai` (`so_bang_lai`),
  ADD KEY `idx_taixe_trangthai` (`trang_thai`);

--
-- Indexes for table `thanh_toan`
--
ALTER TABLE `thanh_toan`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uk_thanhtoan_ma` (`ma_giao_dich`),
  ADD KEY `idx_tt_datxe` (`dat_xe_id`),
  ADD KEY `idx_tt_hopdong` (`hop_dong_id`);

--
-- Indexes for table `thanh_toan_qr`
--
ALTER TABLE `thanh_toan_qr`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `ma_giao_dich` (`ma_giao_dich`),
  ADD KEY `idx_hop_dong` (`hop_dong_id`);

--
-- Indexes for table `thong_tin_nguoi_dung`
--
ALTER TABLE `thong_tin_nguoi_dung`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uk_ttnd_user` (`user_id`),
  ADD UNIQUE KEY `uk_ttnd_cccd` (`cccd`);

--
-- Indexes for table `users`
--
ALTER TABLE `users`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uk_users_email` (`email`),
  ADD UNIQUE KEY `uk_users_google_id` (`google_id`),
  ADD UNIQUE KEY `uq_users_so_dien_thoai` (`so_dien_thoai`);

--
-- Indexes for table `xe`
--
ALTER TABLE `xe`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_xe_chuxe` (`chu_xe_id`),
  ADD KEY `idx_xe_loai` (`loai_xe_id`),
  ADD KEY `idx_xe_trangthai` (`trang_thai`),
  ADD KEY `idx_xe_thanh_pho` (`thanh_pho`);

--
-- Indexes for table `yeu_cau_giao_xe`
--
ALTER TABLE `yeu_cau_giao_xe`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `dat_xe_id` (`dat_xe_id`),
  ADD KEY `idx_khach_hang` (`khach_hang_id`),
  ADD KEY `idx_xe` (`xe_id`),
  ADD KEY `idx_trang_thai` (`trang_thai`),
  ADD KEY `idx_ngay_giao` (`ngay_giao`),
  ADD KEY `idx_yeucau_taixe` (`tai_xe_id`),
  ADD KEY `fk_yeucau_datxe_chitiet` (`dat_xe_id`,`khach_hang_id`,`xe_id`);

--
-- AUTO_INCREMENT for dumped tables
--

--
-- AUTO_INCREMENT for table `bien_ban_ban_giao`
--
ALTER TABLE `bien_ban_ban_giao`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=2;

--
-- AUTO_INCREMENT for table `cai_dat_he_thong`
--
ALTER TABLE `cai_dat_he_thong`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=18;

--
-- AUTO_INCREMENT for table `chi_tiet_chuyen_co_tai_xe`
--
ALTER TABLE `chi_tiet_chuyen_co_tai_xe`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=2;

--
-- AUTO_INCREMENT for table `danh_gia`
--
ALTER TABLE `danh_gia`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `dat_xe`
--
ALTER TABLE `dat_xe`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=100;

--
-- AUTO_INCREMENT for table `hop_dong_thue_xe`
--
ALTER TABLE `hop_dong_thue_xe`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=37;

--
-- AUTO_INCREMENT for table `lich_bao_duong`
--
ALTER TABLE `lich_bao_duong`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=11;

--
-- AUTO_INCREMENT for table `loai_xe`
--
ALTER TABLE `loai_xe`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=3;

--
-- AUTO_INCREMENT for table `phi_phat_sinh`
--
ALTER TABLE `phi_phat_sinh`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=5;

--
-- AUTO_INCREMENT for table `tai_xe`
--
ALTER TABLE `tai_xe`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=11;

--
-- AUTO_INCREMENT for table `thanh_toan`
--
ALTER TABLE `thanh_toan`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=40;

--
-- AUTO_INCREMENT for table `thanh_toan_qr`
--
ALTER TABLE `thanh_toan_qr`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=2;

--
-- AUTO_INCREMENT for table `thong_tin_nguoi_dung`
--
ALTER TABLE `thong_tin_nguoi_dung`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=41;

--
-- AUTO_INCREMENT for table `users`
--
ALTER TABLE `users`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=108;

--
-- AUTO_INCREMENT for table `xe`
--
ALTER TABLE `xe`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=139;

--
-- AUTO_INCREMENT for table `yeu_cau_giao_xe`
--
ALTER TABLE `yeu_cau_giao_xe`
  MODIFY `id` int NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=3;

-- --------------------------------------------------------

--
-- Structure for view `v_kiem_tra_dong_bo`
--
DROP TABLE IF EXISTS `v_kiem_tra_dong_bo`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `v_kiem_tra_dong_bo`  AS SELECT `d`.`id` AS `dat_xe_id`, 'Đơn đã hủy nhưng hợp đồng chưa hủy' AS `van_de` FROM (`dat_xe` `d` join `hop_dong_thue_xe` `h` on((`h`.`dat_xe_id` = `d`.`id`))) WHERE ((`d`.`trang_thai` = 'da_huy') AND (`h`.`trang_thai` <> 'da_huy'))union all select `d`.`id` AS `id`,'Hợp đồng đã hủy nhưng đơn chưa hủy' AS `Hợp đồng đã hủy nhưng đơn chưa hủy` from (`dat_xe` `d` join `hop_dong_thue_xe` `h` on((`h`.`dat_xe_id` = `d`.`id`))) where ((`h`.`trang_thai` = 'da_huy') and (`d`.`trang_thai` <> 'da_huy')) union all select `d`.`id` AS `id`,'Đơn đã hủy nhưng còn giao dịch chờ thanh toán' AS `Đơn đã hủy nhưng còn giao dịch chờ thanh toán` from (`dat_xe` `d` join `thanh_toan` `t` on((`t`.`dat_xe_id` = `d`.`id`))) where ((`d`.`trang_thai` = 'da_huy') and (`t`.`trang_thai` = 'cho_thanh_toan') and (`t`.`loai_thanh_toan` <> 'hoan_tien')) union all select `d`.`id` AS `id`,'Đơn đã duyệt/đang thuê nhưng chưa có hợp đồng' AS `Đơn đã duyệt/đang thuê nhưng chưa có hợp đồng` from `dat_xe` `d` where ((`d`.`trang_thai` in ('da_xac_nhan','dang_thue')) and exists(select 1 from `hop_dong_thue_xe` `h` where (`h`.`dat_xe_id` = `d`.`id`)) is false) union all select `d`.`id` AS `id`,'Đơn đã duyệt/đang thuê nhưng hợp đồng chưa ký' AS `Đơn đã duyệt/đang thuê nhưng hợp đồng chưa ký` from (`dat_xe` `d` join `hop_dong_thue_xe` `h` on((`h`.`dat_xe_id` = `d`.`id`))) where ((`d`.`trang_thai` in ('da_xac_nhan','dang_thue')) and (`h`.`trang_thai` = 'cho_ky')) union all select `d`.`id` AS `id`,'Hợp đồng đã ký/đang thực hiện nhưng thiếu ngày ký' AS `Hợp đồng đã ký/đang thực hiện nhưng thiếu ngày ký` from (`dat_xe` `d` join `hop_dong_thue_xe` `h` on((`h`.`dat_xe_id` = `d`.`id`))) where ((`h`.`trang_thai` in ('da_ky','dang_thuc_hien','hoan_tat')) and (`h`.`ngay_ky` is null)) union all select `d`.`id` AS `id`,'Đơn hoàn thành nhưng hợp đồng chưa hoàn tất' AS `Đơn hoàn thành nhưng hợp đồng chưa hoàn tất` from (`dat_xe` `d` join `hop_dong_thue_xe` `h` on((`h`.`dat_xe_id` = `d`.`id`))) where ((`d`.`trang_thai` = 'da_hoan_thanh') and (`h`.`trang_thai` <> 'hoan_tat')) union all select `d`.`id` AS `id`,'Hợp đồng hoàn tất nhưng đơn chưa hoàn thành' AS `Hợp đồng hoàn tất nhưng đơn chưa hoàn thành` from (`dat_xe` `d` join `hop_dong_thue_xe` `h` on((`h`.`dat_xe_id` = `d`.`id`))) where ((`h`.`trang_thai` = 'hoan_tat') and (`d`.`trang_thai` not in ('da_hoan_thanh','da_huy'))) union all select `d`.`id` AS `id`,'Đơn chờ xác nhận đã quá ngày trả xe' AS `Đơn chờ xác nhận đã quá ngày trả xe` from `dat_xe` `d` where ((`d`.`trang_thai` = 'cho_xac_nhan') and (`d`.`ngay_tra` < curdate())) union all select `d`.`id` AS `id`,'Đơn đang thuê đã quá ngày trả xe' AS `Đơn đang thuê đã quá ngày trả xe` from `dat_xe` `d` where ((`d`.`trang_thai` = 'dang_thue') and (`d`.`ngay_tra` < curdate()))  ;

--
-- Constraints for dumped tables
--

--
-- Constraints for table `bien_ban_ban_giao`
--
ALTER TABLE `bien_ban_ban_giao`
  ADD CONSTRAINT `fk_bienban_datxe` FOREIGN KEY (`dat_xe_id`) REFERENCES `dat_xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_bienban_nguoi_thuc_hien` FOREIGN KEY (`nguoi_thuc_hien_id`) REFERENCES `users` (`id`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Constraints for table `cai_dat_he_thong`
--
ALTER TABLE `cai_dat_he_thong`
  ADD CONSTRAINT `fk_caidat_users` FOREIGN KEY (`nguoi_cap_nhat_id`) REFERENCES `users` (`id`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Constraints for table `chi_tiet_chuyen_co_tai_xe`
--
ALTER TABLE `chi_tiet_chuyen_co_tai_xe`
  ADD CONSTRAINT `fk_chi_tiet_chuyen_dat_xe` FOREIGN KEY (`dat_xe_id`) REFERENCES `dat_xe` (`id`) ON DELETE CASCADE;

--
-- Constraints for table `danh_gia`
--
ALTER TABLE `danh_gia`
  ADD CONSTRAINT `fk_danhgia_datxe` FOREIGN KEY (`dat_xe_id`) REFERENCES `dat_xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_danhgia_datxe_chitiet` FOREIGN KEY (`dat_xe_id`,`user_id`,`xe_id`) REFERENCES `dat_xe` (`id`, `khach_hang_id`, `xe_id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_danhgia_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_danhgia_xe` FOREIGN KEY (`xe_id`) REFERENCES `xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE;

--
-- Constraints for table `dat_xe`
--
ALTER TABLE `dat_xe`
  ADD CONSTRAINT `fk_datxe_chu_xe` FOREIGN KEY (`chu_xe_id`) REFERENCES `users` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_datxe_khach_hang` FOREIGN KEY (`khach_hang_id`) REFERENCES `users` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_datxe_taixe` FOREIGN KEY (`tai_xe_id`) REFERENCES `tai_xe` (`id`) ON DELETE SET NULL ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_datxe_xe` FOREIGN KEY (`xe_id`) REFERENCES `xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE;

--
-- Constraints for table `hop_dong_thue_xe`
--
ALTER TABLE `hop_dong_thue_xe`
  ADD CONSTRAINT `fk_hopdong_datxe` FOREIGN KEY (`dat_xe_id`) REFERENCES `dat_xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_hopdong_nguoi_tao` FOREIGN KEY (`nguoi_tao_id`) REFERENCES `users` (`id`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Constraints for table `lich_bao_duong`
--
ALTER TABLE `lich_bao_duong`
  ADD CONSTRAINT `fk_baoduong_xe` FOREIGN KEY (`xe_id`) REFERENCES `xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE;

--
-- Constraints for table `phi_phat_sinh`
--
ALTER TABLE `phi_phat_sinh`
  ADD CONSTRAINT `fk_phi_datxe` FOREIGN KEY (`dat_xe_id`) REFERENCES `dat_xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_phi_nguoi_tao` FOREIGN KEY (`nguoi_tao_id`) REFERENCES `users` (`id`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Constraints for table `thanh_toan`
--
ALTER TABLE `thanh_toan`
  ADD CONSTRAINT `fk_tt_datxe` FOREIGN KEY (`dat_xe_id`) REFERENCES `dat_xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_tt_hopdong` FOREIGN KEY (`hop_dong_id`) REFERENCES `hop_dong_thue_xe` (`id`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Constraints for table `thong_tin_nguoi_dung`
--
ALTER TABLE `thong_tin_nguoi_dung`
  ADD CONSTRAINT `fk_ttnd_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Constraints for table `xe`
--
ALTER TABLE `xe`
  ADD CONSTRAINT `fk_xe_chu_xe` FOREIGN KEY (`chu_xe_id`) REFERENCES `users` (`id`) ON DELETE SET NULL ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_xe_loai` FOREIGN KEY (`loai_xe_id`) REFERENCES `loai_xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE;

--
-- Constraints for table `yeu_cau_giao_xe`
--
ALTER TABLE `yeu_cau_giao_xe`
  ADD CONSTRAINT `fk_yeucau_datxe` FOREIGN KEY (`dat_xe_id`) REFERENCES `dat_xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_yeucau_datxe_chitiet` FOREIGN KEY (`dat_xe_id`,`khach_hang_id`,`xe_id`) REFERENCES `dat_xe` (`id`, `khach_hang_id`, `xe_id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_yeucau_khachhang` FOREIGN KEY (`khach_hang_id`) REFERENCES `users` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_yeucau_taixe` FOREIGN KEY (`tai_xe_id`) REFERENCES `tai_xe` (`id`) ON DELETE SET NULL ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_yeucau_xe` FOREIGN KEY (`xe_id`) REFERENCES `xe` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
