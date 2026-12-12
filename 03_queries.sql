-- =====================================================================
-- 도서 대여 DB : 핵심 쿼리 15개
-- 기본 조회 4 (Q01~Q04) / 조인 4 (Q05~Q08) / 집계 3 (Q09~Q11)
-- 서브쿼리 1 (Q12) / 수정·삭제 2 (Q13~Q14) / 인덱스 1 (Q15)
--
-- 결과가 항상 같도록 기준일을 '2026-12-12'로 고정했다.
-- 실제 서비스라면 CURRENT_DATE(표준 SQL)로 바꾸면 된다.
-- =====================================================================
PRAGMA foreign_keys = ON;  -- [SQLite 전용]

-- ---------- 기본 조회 ----------

-- [Q01] 2018년 이후 출간된 도서를 최신순으로 확인한다. (WHERE, ORDER BY)
SELECT id, title, author, published_year
FROM book
WHERE published_year >= 2018
ORDER BY published_year DESC, title;

-- [Q02] 제목이나 저자에 '한강' 또는 'SQL'이 들어간 도서를 검색한다. (LIKE)
SELECT id, register_no, title, author
FROM book
WHERE title LIKE '%SQL%'
   OR author LIKE '%한강%'
ORDER BY title;

-- [Q03] 최근 30일(2026-11-12 ~ 2026-12-12)의 대여 기록을 최신순으로 확인한다. (날짜 범위)
SELECT id, member_id, book_id, rented_at, due_at, returned_at
FROM rental
WHERE rented_at BETWEEN '2026-11-12' AND '2026-12-12'
ORDER BY rented_at DESC;

-- [Q04] 가장 최근에 가입한 활동 회원 5명을 확인한다. (ORDER BY + LIMIT)
-- LIMIT은 SQLite/MySQL/PostgreSQL 문법이다. (표준 SQL은 FETCH FIRST 5 ROWS ONLY)
SELECT id, name, email, joined_at
FROM member
WHERE status = 'ACTIVE'
ORDER BY joined_at DESC
LIMIT 5;

-- ---------- 조인 ----------

-- [Q05] 지금 대여 중인 책과 빌려간 회원을 반납 예정일 순으로 확인한다. (INNER JOIN, 3개 테이블)
SELECT r.id AS rental_id, b.title, m.name AS member_name, r.rented_at, r.due_at
FROM rental AS r
INNER JOIN member AS m ON m.id = r.member_id
INNER JOIN book   AS b ON b.id = r.book_id
WHERE r.returned_at IS NULL
ORDER BY r.due_at;

-- [Q06] '김민준' 회원의 대여 이력을 책 제목, 카테고리와 함께 확인한다. (INNER JOIN, 4개 테이블)
SELECT m.name AS member_name, b.title, c.name AS category_name, r.rented_at, r.returned_at
FROM member AS m
INNER JOIN rental   AS r ON r.member_id = m.id
INNER JOIN book     AS b ON b.id = r.book_id
INNER JOIN category AS c ON c.id = b.category_id
WHERE m.email = 'minjun@example.com'  -- 이름은 중복될 수 있으므로 UNIQUE인 email로 찾는다.
ORDER BY r.rented_at;

-- [Q07] 한 번도 대여되지 않은 도서를 찾는다. (LEFT JOIN + IS NULL)
SELECT b.id, b.title, b.author
FROM book AS b
LEFT JOIN rental AS r ON r.book_id = b.id
WHERE r.id IS NULL
ORDER BY b.id;

-- [Q08] 모든 도서가 지금 대여 가능한지 확인한다. (LEFT JOIN, 조건은 ON에)
-- 미반납 조건을 WHERE가 아니라 ON에 두어야, 대여 이력만 있는 책도 결과에서 빠지지 않는다.
SELECT b.id, b.title,
       CASE WHEN r.id IS NULL THEN '대여 가능' ELSE '대여 중' END AS availability,
       r.due_at
FROM book AS b
LEFT JOIN rental AS r ON r.book_id = b.id AND r.returned_at IS NULL
ORDER BY b.id;

-- ---------- 집계 ----------

-- [Q09] 회원별 대여 횟수를 0회인 회원까지 포함해 많은 순으로 확인한다. (COUNT + GROUP BY)
-- COUNT(*)는 대여가 없는 회원도 1로 세므로 COUNT(r.id)를 쓴다.
SELECT m.id, m.name, COUNT(r.id) AS rental_count
FROM member AS m
LEFT JOIN rental AS r ON r.member_id = m.id
GROUP BY m.id, m.name
ORDER BY rental_count DESC, m.id;

-- [Q10] 카테고리별 보유 권수, 총 도서 금액, 평균 가격을 확인한다. (COUNT, SUM, AVG + GROUP BY)
SELECT c.name AS category_name,
       COUNT(b.id)            AS book_count,
       SUM(b.price)           AS total_price,
       ROUND(AVG(b.price), 0) AS avg_price
FROM category AS c
INNER JOIN book AS b ON b.category_id = c.id
GROUP BY c.id, c.name
ORDER BY book_count DESC, c.id;

-- [Q11] 3회 이상 대여된 인기 도서를 많이 대여된 순으로 확인한다. (COUNT + GROUP BY + HAVING)
SELECT b.id, b.title, COUNT(*) AS rental_count
FROM rental AS r
INNER JOIN book AS b ON b.id = r.book_id
GROUP BY b.id, b.title
HAVING COUNT(*) >= 3
ORDER BY rental_count DESC, b.id;

-- ---------- 서브쿼리 ----------

-- [Q12] 대여 기록이 한 번도 없는 회원을 찾는다. (서브쿼리 NOT EXISTS)
SELECT m.id, m.name, m.status, m.joined_at
FROM member AS m
WHERE NOT EXISTS (
    SELECT 1
    FROM rental AS r
    WHERE r.member_id = m.id
)
ORDER BY m.id;

-- ---------- 데이터 수정 및 삭제 ----------

-- [Q13] 반납 예정일이 지난 미반납 대여를 연체 상태로 바꾼다. (UPDATE, 전/후 비교)
SELECT id, member_id, book_id, due_at, status AS status_before
FROM rental
WHERE returned_at IS NULL
ORDER BY due_at;

UPDATE rental
SET status = 'OVERDUE'
WHERE returned_at IS NULL
  AND status = 'RENTED'
  AND due_at < '2026-12-12';

SELECT id, member_id, book_id, due_at, status AS status_after
FROM rental
WHERE returned_at IS NULL
ORDER BY due_at;

-- [Q14] 탈퇴했고 대여 이력도 없는 회원을 삭제한다. (DELETE, 전/후 비교)
-- 이력이 있는 탈퇴 회원(임건우)은 rental이 참조하므로 삭제 대상에서 제외한다.
SELECT id, name, status AS status_before_delete
FROM member
WHERE status = 'WITHDRAWN'
ORDER BY id;

DELETE FROM member
WHERE status = 'WITHDRAWN'
  AND NOT EXISTS (SELECT 1 FROM rental AS r WHERE r.member_id = member.id);

SELECT id, name, status AS status_after_delete
FROM member
WHERE status = 'WITHDRAWN'
ORDER BY id;

-- ---------- 인덱스 ----------

-- [Q15] 회원별 대여 조회용 인덱스를 만들고 실행 계획이 SCAN → SEARCH로 바뀌는지 확인한다. (CREATE INDEX)
-- 적용 이유: rental은 계속 쌓이는 테이블이고 member_id는 조인과 WHERE에 자주 쓰이지만, FK에는 인덱스가 자동으로 생기지 않는다.
-- [SQLite 전용] EXPLAIN QUERY PLAN (MySQL/PostgreSQL은 EXPLAIN)
DROP INDEX IF EXISTS idx_rental_member_id;

EXPLAIN QUERY PLAN
SELECT * FROM rental WHERE member_id = 1;

CREATE INDEX idx_rental_member_id ON rental (member_id);

EXPLAIN QUERY PLAN
SELECT * FROM rental WHERE member_id = 1;
