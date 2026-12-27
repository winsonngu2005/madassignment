CREATE TABLE IF NOT EXISTS push_devices (
    fid VARCHAR(255) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    session_digest CHAR(64) NOT NULL,
    last_inbox_id INT NOT NULL DEFAULT 0,
    retry_after DATETIME NULL,
    FOREIGN KEY (session_digest) REFERENCES sessions(digest) ON DELETE CASCADE
) ENGINE=InnoDB;
