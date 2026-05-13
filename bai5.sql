create database bai5_ss11;
use bai5_ss11;

CREATE TABLE Patients (
    patient_id INT PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    phone VARCHAR(15) UNIQUE NOT NULL,
    date_of_birth DATE
);

CREATE TABLE Departments (
    dept_id INT PRIMARY KEY,
    dept_name VARCHAR(100) NOT NULL
);

CREATE TABLE Beds (
    bed_id INT PRIMARY KEY,
    dept_id INT NOT NULL,
    patient_id INT DEFAULT NULL, -- NULL nghĩa là giường trống
    FOREIGN KEY (dept_id) REFERENCES Departments(dept_id),
    FOREIGN KEY (patient_id) REFERENCES Patients(patient_id)
);

CREATE TABLE Appointments (
    appointment_id INT PRIMARY KEY,
    patient_id INT NOT NULL,
    appointment_date DATETIME NOT NULL,
	status VARCHAR(20) NOT NULL DEFAULT 'Pending', -- 'Pending', 'Completed', 'Cancelled'
    FOREIGN KEY (patient_id) REFERENCES Patients(patient_id)
);


INSERT INTO Departments (dept_id, dept_name) VALUES
(1, 'Khoa Ngoai'),
(2, 'Khoa Noi'),
(3, 'Khoa ICU');


INSERT INTO Patients (patient_id, full_name, phone, date_of_birth) VALUES
(1, 'Nguyen Van An', '0901111222', '1990-05-15'),
(2, 'Tran Thi Binh', '0912222333', '1985-08-20'),
(3, 'Le Hoang Cuong', '0923333444', '2000-12-01');


INSERT INTO Beds (bed_id, dept_id, patient_id) VALUES
(101, 1, 1),    -- Bệnh nhân 1 đang nằm giường 101 Khoa Ngoại
(201, 2, NULL), -- Giường 201 Khoa Nội đang trống
(301, 3, 2);    -- Bệnh nhân 2 đang nằm ICU

INSERT INTO Appointments (appointment_id, patient_id, appointment_date, status ) VALUES
(104, 1, '2026-06-10 08:30:00', 'Pending'),
(105, 2, '2026-05-01 09:00:00', 'Completed'),
(106, 3, '2026-05-02 10:00:00', 'Cancelled');


-- 1 procedure chính: có giường trống -> đẩy bệnh nhân vào và khóa giường (gán giường).
-- 									-> Trạng thái hồ sơ 'Completed': nếu bấm nút chuyển phòng -> báo lỗi, hủy giao dịch
-- 1 procedure phụ: Dò tìm giường trống -> có : chuyển sang procedure chính
-- 										-> không có: giữ nguyên, in ra thông báo: 'Từ chối: Khoa [Tên Khoa] đã hết giường'


DELIMITER //

CREATE PROCEDURE Secondary_procedure (
    s_patient_id INT,
    s_dept_id INT,
    OUT id_empty_room INT
)
BEGIN
    DECLARE stt VARCHAR(20);
    DECLARE dept VARCHAR(100);
    -- Lấy trạng thái hồ sơ
    SELECT status INTO stt
    FROM Appointments
    WHERE patient_id = s_patient_id
    LIMIT 1;
    -- Nếu đã xuất viện
    IF stt = 'Completed' THEN
        SET id_empty_room = NULL;
        SELECT 'Bệnh nhân đã xuất viện' AS Announcement;
    ELSE
        -- kiểm tra khoa tồn tại
        IF NOT EXISTS (
            SELECT 1 FROM Departments WHERE dept_id = s_dept_id
        ) THEN
            SET id_empty_room = NULL;
            SELECT 'Error: Department does not exist' AS Announcement;
        ELSE
            -- Lấy tên khoa
            SELECT dept_name INTO dept
            FROM Departments
            WHERE dept_id = s_dept_id;
            -- Kiểm tra giường
            IF NOT EXISTS (
                SELECT 1
                FROM Beds
                WHERE dept_id = s_dept_id
                AND patient_id IS NULL
            ) THEN
                SET id_empty_room = NULL;
                SELECT CONCAT('Từ chối: ', dept, ' đã hết giường') AS Announcement;
            ELSE
                -- Lấy giường trống
                SELECT bed_id INTO id_empty_room
                FROM Beds
                WHERE dept_id = s_dept_id
                AND patient_id IS NULL
                LIMIT 1;
                SELECT id_empty_room AS Announcement;
            END IF;
        END IF;
    END IF;
END //

DELIMITER ;

CALL Secondary_procedure(1, 2, @id_empty_room);


DELIMITER //

CREATE PROCEDURE Master_transfer_patient (
    p_patient_id INT,
    p_target_dept_id INT
)
BEGIN
    DECLARE v_empty_bed INT;
    DECLARE v_current_bed INT;

    START TRANSACTION;

    -- 1. Gọi procedure phụ
    CALL Secondary_procedure(p_patient_id, p_target_dept_id, v_empty_bed);

    -- 2. không có giường -> dừng  (KHÔNG giải phóng )
    IF v_empty_bed IS NULL THEN
        ROLLBACK;
    ELSE
        -- 3. Lấy giường hiện tại của bệnh nhân
        SELECT bed_id INTO v_current_bed
        FROM Beds
        WHERE patient_id = p_patient_id
        LIMIT 1;
        -- 4. Gán giường mới
        UPDATE Beds
        SET patient_id = p_patient_id
        WHERE bed_id = v_empty_bed;
        -- 5. Giải phóng giường cũ
        UPDATE Beds
        SET patient_id = NULL
        WHERE bed_id = v_current_bed;
        COMMIT;
        SELECT CONCAT('Success: Patient moved to bed ', v_empty_bed) AS Message;
    END IF;
END //
DELIMITER ;

CALL Master_transfer_patient(1, 2);
CALL Master_transfer_patient(1, 3);
CALL Master_transfer_patient(2, 2);
CALL Master_transfer_patient(1, 999);

-- [Start]
--    |
-- Nhận yêu cầu chuyển khoa (patient_id, dept_id)
--    |
-- CHECK 1: Dept có tồn tại?
--    |- NO -> "Error: Department does not exist" -> END
--    |- YES 
--        |
-- 	CHECK 2: Trạng thái bệnh nhân = Completed?
-- 	   |- YES -> "Patient already discharged" -> END
-- 	   |- NO 
-- 		  |
-- 	Gọi Secondary_procedure (tìm giường)
-- 	   |
-- 	CHECK 3: Có giường trống?
-- 	   |- NO -> "Từ chối: Khoa X đã hết giường" -> END (KHÔNG giải phóng giường cũ)
-- 	   |- YES 
-- 		   |
-- 		BEGIN TRANSACTION
-- 		   |
-- 		Lấy giường hiện tại
-- 		   |
-- 		Gán bệnh nhân vào giường mới
-- 		   |
-- 		Giải phóng giường cũ
-- 		   |
-- 		COMMIT
-- 		   |
-- 		"Success"
-- 		   |
-- 		[End]
