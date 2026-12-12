CREATE TABLE IF NOT EXISTS change_signal (
    id TINYINT PRIMARY KEY,
    revision CHAR(32) NOT NULL
) ENGINE=InnoDB;
INSERT IGNORE INTO change_signal VALUES (1, REPLACE(UUID(), '-', ''));
