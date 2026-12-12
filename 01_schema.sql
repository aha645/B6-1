-- =====================================================================
-- 도서 대여 DB : 스키마 생성 (SQLite 3)
-- 실행 순서: 01_schema.sql → 02_seed.sql → 03_queries.sql → 04_bonus.sql
--
-- 관계 (1:N)
--   category 1 ── N book     (book.category_id  → category.id)
--   member   1 ── N rental   (rental.member_id  → member.id)
--   book     1 ── N rental   (rental.book_id    → book.id)
-- =====================================================================

-- [SQLite 전용] SQLite는 FK 검사가 기본적으로 꺼져 있고, "접속할 때마다" 켜야 한다.
PRAGMA foreign_keys = ON;

-- 다시 실행할 수 있도록 자식 테이블부터 삭제한다.
DROP TABLE IF EXISTS rental;
DROP TABLE IF EXISTS book;
DROP TABLE IF EXISTS member;
DROP TABLE IF EXISTS category;

-- 도서 분류
CREATE TABLE category (
    id    INTEGER      PRIMARY KEY,
    name  VARCHAR(30)  NOT NULL UNIQUE
);

-- 회원
CREATE TABLE member (
    id         INTEGER       PRIMARY KEY,
    name       VARCHAR(30)   NOT NULL,
    email      VARCHAR(100)  NOT NULL UNIQUE,
    status     VARCHAR(10)   NOT NULL DEFAULT 'ACTIVE'
               CHECK (status IN ('ACTIVE', 'WITHDRAWN')),
    joined_at  DATE          NOT NULL
);

-- 도서: 1행 = 실물 책 1권 (register_no는 도서관이 책마다 붙이는 등록번호)
CREATE TABLE book (
    id              INTEGER       PRIMARY KEY,
    register_no     VARCHAR(10)   NOT NULL UNIQUE,
    title           VARCHAR(100)  NOT NULL,
    author          VARCHAR(50)   NOT NULL,
    published_year  INTEGER       NOT NULL,
    price           INTEGER       NOT NULL CHECK (price >= 0),
    category_id     INTEGER       NOT NULL,
    FOREIGN KEY (category_id) REFERENCES category (id) ON DELETE RESTRICT
);

-- 대여 기록: 회원과 도서를 잇는 테이블. returned_at이 NULL이면 아직 반납하지 않은 것
CREATE TABLE rental (
    id           INTEGER      PRIMARY KEY,
    member_id    INTEGER      NOT NULL,
    book_id      INTEGER      NOT NULL,
    rented_at    DATE         NOT NULL,
    due_at       DATE         NOT NULL,
    returned_at  DATE,
    status       VARCHAR(10)  NOT NULL DEFAULT 'RENTED'
                 CHECK (status IN ('RENTED', 'OVERDUE', 'RETURNED')),
    FOREIGN KEY (member_id) REFERENCES member (id) ON DELETE RESTRICT,
    FOREIGN KEY (book_id)   REFERENCES book (id)   ON DELETE RESTRICT,
    CHECK (due_at >= rented_at),
    CHECK (returned_at IS NULL OR returned_at >= rented_at),
    -- 상태와 반납일이 서로 모순되지 않게 한다.
    CHECK ((status = 'RETURNED' AND returned_at IS NOT NULL)
        OR (status <> 'RETURNED' AND returned_at IS NULL))
);

-- 같은 책이 동시에 두 번 대여되는 것을 막는다. (미반납 기록은 책마다 최대 1건)
-- [SQLite/PostgreSQL 문법] WHERE가 붙은 부분 인덱스. MySQL은 지원하지 않는다.
CREATE UNIQUE INDEX uq_rental_book_not_returned
    ON rental (book_id)
    WHERE returned_at IS NULL;
