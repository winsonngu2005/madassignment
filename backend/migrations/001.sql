CREATE TABLE IF NOT EXISTS users (
 id INT AUTO_INCREMENT PRIMARY KEY, role ENUM('admin','staff','resident') NOT NULL,
 name VARCHAR(100) NOT NULL, email VARCHAR(254) UNIQUE NOT NULL, phone VARCHAR(25) DEFAULT '',
 password_hash VARCHAR(255) NOT NULL, archived BOOLEAN DEFAULT FALSE, alerts BOOLEAN DEFAULT TRUE,
 duty_status ENUM('on_duty','off_duty') DEFAULT 'on_duty', zones JSON NOT NULL, professions JSON NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions (
 digest CHAR(64) PRIMARY KEY, user_id INT NOT NULL REFERENCES users(id), expires DATETIME NOT NULL
);
CREATE TABLE IF NOT EXISTS attempts (
 client CHAR(64), created DATETIME DEFAULT CURRENT_TIMESTAMP, INDEX(client,created)
);
CREATE TABLE IF NOT EXISTS categories (
 id INT PRIMARY KEY, code VARCHAR(50) UNIQUE, name VARCHAR(80), sla_hours INT, profession VARCHAR(50)
);
INSERT IGNORE INTO categories VALUES
(1,'lighting','Lighting',48,'electrician'),(2,'garbage','Garbage Collection',24,'sanitation'),
(3,'facility','Public Facility',72,'maintenance'),(4,'noise','Noise Disturbance',48,'noise_control'),
(5,'leak_plumbing_electrical','Leak / Plumbing & Electrical',48,'plumbing_electrical_repair'),
(6,'cleaning','Cleaning',24,'cleaner'),(7,'masonry','Masonry / Odd-job',72,'masonry_odd_job'),(8,'others','Others',48,NULL);
CREATE TABLE IF NOT EXISTS tickets (
 id INT AUTO_INCREMENT PRIMARY KEY, resident_id INT NOT NULL, category_id INT NOT NULL,
 ticket_no VARCHAR(40) UNIQUE, status ENUM('pending','accepted','in_progress','completed','cancelled','rejected') NOT NULL,
 assignee_id INT, co_assignee_id INT, version INT DEFAULT 1, details JSON NOT NULL,
 review_due DATETIME, removed BOOLEAN DEFAULT FALSE,
 FOREIGN KEY(resident_id) REFERENCES users(id), FOREIGN KEY(assignee_id) REFERENCES users(id),
 FOREIGN KEY(co_assignee_id) REFERENCES users(id), FOREIGN KEY(category_id) REFERENCES categories(id),
 INDEX(status,review_due), INDEX(resident_id,id)
);
CREATE TABLE IF NOT EXISTS events (
 id INT AUTO_INCREMENT PRIMARY KEY, ticket_id INT NOT NULL, actor_id INT, details JSON NOT NULL,
 FOREIGN KEY(ticket_id) REFERENCES tickets(id), FOREIGN KEY(actor_id) REFERENCES users(id)
);
CREATE TABLE IF NOT EXISTS media (
 id INT AUTO_INCREMENT PRIMARY KEY, ticket_id INT NOT NULL, image MEDIUMBLOB NOT NULL,
 FOREIGN KEY(ticket_id) REFERENCES tickets(id)
);
CREATE TABLE IF NOT EXISTS inbox (
 id INT AUTO_INCREMENT PRIMARY KEY, user_id INT NOT NULL, message VARCHAR(255), ticket_id INT,
 seen BOOLEAN DEFAULT FALSE, created_at DATETIME DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(user_id) REFERENCES users(id)
);
CREATE TABLE IF NOT EXISTS posts (
 id INT AUTO_INCREMENT PRIMARY KEY, author INT NOT NULL, topic VARCHAR(40), title VARCHAR(140),
 body TEXT NOT NULL, parent INT, created_at DATETIME DEFAULT CURRENT_TIMESTAMP, hidden BOOLEAN DEFAULT FALSE,
 moderator INT, reason VARCHAR(500), moderated_at DATETIME, FOREIGN KEY(author) REFERENCES users(id),
 FOREIGN KEY(parent) REFERENCES posts(id)
);
CREATE TABLE IF NOT EXISTS reactions (
 post_id INT, user_id INT, liked BOOLEAN DEFAULT FALSE, flagged BOOLEAN DEFAULT FALSE,
 PRIMARY KEY(post_id,user_id), FOREIGN KEY(post_id) REFERENCES posts(id), FOREIGN KEY(user_id) REFERENCES users(id)
);
CREATE TABLE IF NOT EXISTS submissions (
 user_id INT, nonce VARCHAR(80), fingerprint CHAR(64), ticket_id INT,
 PRIMARY KEY(user_id,nonce), FOREIGN KEY(ticket_id) REFERENCES tickets(id)
);