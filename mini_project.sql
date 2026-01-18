DROP DATABASE IF EXISTS mini_social;
CREATE DATABASE mini_social;
USE mini_social;

-- USERS
CREATE TABLE Users (
    user_id INT PRIMARY KEY AUTO_INCREMENT,
    username VARCHAR(50) UNIQUE NOT NULL,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- POSTS
CREATE TABLE Posts (
    post_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    like_count INT DEFAULT 0,
    FOREIGN KEY(user_id) REFERENCES Users(user_id)
);

-- COMMENTS
CREATE TABLE Comments (
    comment_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT NOT NULL,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY(post_id) REFERENCES Posts(post_id),
    FOREIGN KEY(user_id) REFERENCES Users(user_id)
);

-- LIKES
CREATE TABLE Likes (
    user_id INT NOT NULL,
    post_id INT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY(user_id, post_id),
    FOREIGN KEY(user_id) REFERENCES Users(user_id),
    FOREIGN KEY(post_id) REFERENCES Posts(post_id)
);

-- FRIENDS
CREATE TABLE Friends (
    user_id INT NOT NULL,
    friend_id INT NOT NULL,
    status VARCHAR(20) CHECK (status IN ('pending', 'accepted')),
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY(user_id, friend_id),
    FOREIGN KEY(user_id) REFERENCES Users(user_id),
    FOREIGN KEY(friend_id) REFERENCES Users(user_id)
);

-- LOG TABLES
CREATE TABLE user_log (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT,
    action VARCHAR(100),
    log_time DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE post_log (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT,
    user_id INT,
    action VARCHAR(100),
    log_time DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE friend_log (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT,
    friend_id INT,
    action VARCHAR(100),
    log_time DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE like_log (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT,
    post_id INT,
    action VARCHAR(100),
    log_time DATETIME DEFAULT CURRENT_TIMESTAMP
);
DELIMITER $$

CREATE PROCEDURE sp_register_user(
    IN p_username VARCHAR(50),
    IN p_password VARCHAR(255),
    IN p_email VARCHAR(100)
)
BEGIN
    IF EXISTS(SELECT 1 FROM Users WHERE username = p_username) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Username duplicated';
    END IF;

    IF EXISTS(SELECT 1 FROM Users WHERE email = p_email) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Email duplicated';
    END IF;

    INSERT INTO Users(username,password,email)
    VALUES(p_username,p_password,p_email);
END$$

DELIMITER ;

-- TRIGGER LOG USER REGISTER
DELIMITER $$

CREATE TRIGGER trg_user_after_insert
AFTER INSERT ON Users
FOR EACH ROW
BEGIN
    INSERT INTO user_log(user_id, action)
    VALUES(NEW.user_id,'REGISTER');
END$$

DELIMITER ;
DELIMITER $$

CREATE PROCEDURE sp_create_post(
    IN p_user_id INT,
    IN p_content TEXT
)
BEGIN
    IF p_content IS NULL OR p_content = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Content empty';
    END IF;

    INSERT INTO Posts(user_id,content)
    VALUES(p_user_id,p_content);
END$$

DELIMITER ;

-- TRIGGER LOG
DELIMITER $$

CREATE TRIGGER trg_post_after_insert
AFTER INSERT ON Posts
FOR EACH ROW
BEGIN
    INSERT INTO post_log(post_id,user_id,action)
    VALUES(NEW.post_id, NEW.user_id, 'CREATE_POST');
END$$

DELIMITER ;
-- TRIGGER INCREASE LIKE
DELIMITER $$

CREATE TRIGGER trg_like_after_insert
AFTER INSERT ON Likes
FOR EACH ROW
BEGIN
    UPDATE Posts SET like_count = like_count + 1 WHERE post_id = NEW.post_id;
    INSERT INTO like_log(user_id,post_id,action) VALUES(NEW.user_id,NEW.post_id,'LIKE');
END$$

DELIMITER ;

-- TRIGGER DECREASE LIKE
DELIMITER $$

CREATE TRIGGER trg_like_after_delete
AFTER DELETE ON Likes
FOR EACH ROW
BEGIN
    UPDATE Posts SET like_count = like_count - 1 WHERE post_id = OLD.post_id;
    INSERT INTO like_log(user_id,post_id,action) VALUES(OLD.user_id,OLD.post_id,'UNLIKE');
END$$

DELIMITER ;
DELIMITER $$

CREATE PROCEDURE sp_send_friend_request(
    IN p_user INT,
    IN p_friend INT
)
BEGIN
    IF p_user = p_friend THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Cant add yourself';
    END IF;

    IF EXISTS(SELECT 1 FROM Friends WHERE user_id=p_user AND friend_id=p_friend) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Request existed';
    END IF;

    INSERT INTO Friends(user_id,friend_id,status) VALUES(p_user,p_friend,'pending');
END$$

DELIMITER ;

DELIMITER $$

CREATE TRIGGER trg_friend_after_insert
AFTER INSERT ON Friends
FOR EACH ROW
BEGIN
    INSERT INTO friend_log(user_id,friend_id,action)
    VALUES(NEW.user_id,NEW.friend_id,'SEND_REQUEST');
END$$

DELIMITER ;
DELIMITER $$

CREATE TRIGGER trg_friend_after_update
AFTER UPDATE ON Friends
FOR EACH ROW
BEGIN
    IF NEW.status='accepted' AND OLD.status='pending' THEN
        IF NOT EXISTS(SELECT 1 FROM Friends WHERE user_id=NEW.friend_id AND friend_id=NEW.user_id) THEN
            INSERT INTO Friends(user_id,friend_id,status) VALUES(NEW.friend_id,NEW.user_id,'accepted');
        END IF;

        INSERT INTO friend_log(user_id,friend_id,action)
        VALUES(NEW.user_id,NEW.friend_id,'ACCEPT');
    END IF;
END$$

DELIMITER ;
DELIMITER $$

CREATE PROCEDURE sp_delete_friend(
    IN p_user INT,
    IN p_friend INT
)
BEGIN
    START TRANSACTION;
    DELETE FROM Friends WHERE user_id=p_user AND friend_id=p_friend;
    DELETE FROM Friends WHERE user_id=p_friend AND friend_id=p_user;
    COMMIT;
END$$

DELIMITER ;
DELIMITER $$

CREATE PROCEDURE sp_delete_post(
    IN p_post_id INT,
    IN p_user_id INT
)
BEGIN
    DECLARE owner INT;
    SELECT user_id INTO owner FROM Posts WHERE post_id=p_post_id;

    IF owner != p_user_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Not post owner';
    END IF;

    START TRANSACTION;
        DELETE FROM Likes WHERE post_id=p_post_id;
        DELETE FROM Comments WHERE post_id=p_post_id;
        DELETE FROM Posts WHERE post_id=p_post_id;
    COMMIT;
END$$

DELIMITER ;
DELIMITER $$

CREATE PROCEDURE sp_delete_user(
    IN p_user_id INT
)
BEGIN
    START TRANSACTION;

        DELETE FROM Likes WHERE user_id=p_user_id;
        DELETE FROM Likes WHERE post_id IN (SELECT post_id FROM Posts WHERE user_id=p_user_id);

        DELETE FROM Comments WHERE user_id=p_user_id;
        DELETE FROM Comments WHERE post_id IN (SELECT post_id FROM Posts WHERE user_id=p_user_id);

        DELETE FROM Friends WHERE user_id=p_user_id OR friend_id=p_user_id;

        DELETE FROM Posts WHERE user_id=p_user_id;

        DELETE FROM Users WHERE user_id=p_user_id;

    COMMIT;
END$$

DELIMITER ;
