-- =====================================================================
-- 도서 대여 DB : 보너스 과제
-- B1 조인 vs 서브쿼리 / B2 정합성 깨뜨려 보기 / B3 핵심 지표 3개
-- 주의: B2-1 ~ B2-4는 "일부러 에러를 내는" 문장이다. 하나씩 실행한다.
-- =====================================================================
PRAGMA foreign_keys = ON;  -- [SQLite 전용]

-- ---------- B1. 같은 요구를 두 방식으로: 소설을 빌린 적 있는 회원 ----------

-- [B1-1] JOIN 방식: 대여 건수만큼 회원이 중복되므로 DISTINCT가 필요하다.
SELECT DISTINCT m.id, m.name
FROM member AS m
INNER JOIN rental   AS r ON r.member_id = m.id
INNER JOIN book     AS b ON b.id = r.book_id
INNER JOIN category AS c ON c.id = b.category_id
WHERE c.name = '소설'
ORDER BY m.id;

-- [B1-2] 서브쿼리 방식: "존재하는가"만 확인하므로 중복이 생기지 않는다.
SELECT m.id, m.name
FROM member AS m
WHERE EXISTS (
    SELECT 1
    FROM rental AS r
    INNER JOIN book     AS b ON b.id = r.book_id
    INNER JOIN category AS c ON c.id = b.category_id
    WHERE r.member_id = m.id
      AND c.name = '소설'
)
ORDER BY m.id;

-- [B1-3] DISTINCT가 없으면 JOIN 결과가 몇 행으로 늘어나는지 확인한다.
SELECT COUNT(*) AS joined_rows, COUNT(DISTINCT r.member_id) AS distinct_members
FROM rental AS r
INNER JOIN book     AS b ON b.id = r.book_id
INNER JOIN category AS c ON c.id = b.category_id
WHERE c.name = '소설';

-- ---------- B2. 데이터 정합성 깨뜨려 보기 ----------

-- [B2-1] 없는 회원(999)으로 대여를 넣으면 FK 에러가 난다.
-- 해결: 회원을 먼저 등록하거나, 존재하는 member_id를 사용한다.
INSERT INTO rental (member_id, book_id, rented_at, due_at)
VALUES (999, 1, '2026-12-12', '2026-12-26');

-- [B2-2] 대여 기록이 있는 도서를 삭제하면 FK 에러가 난다. (고아 대여 기록 방지)
-- 해결: 이력을 남겨야 하므로 도서를 삭제하지 않는다. 꼭 지워야 하면 자식인 rental부터 정리한다.
DELETE FROM book WHERE id = 4;

-- [B2-3] 이미 있는 이메일로 가입하면 UNIQUE 에러가 난다.
-- 해결: 다른 이메일을 쓰거나, 기존 회원 정보를 UPDATE한다.
INSERT INTO member (name, email, joined_at)
VALUES ('김민준', 'minjun@example.com', '2026-12-12');

-- [B2-4] 대여 중인 책(4번)을 또 대여하면 UNIQUE 에러가 난다. (중복 대여 방지)
-- 해결: 기존 대여의 returned_at과 status를 먼저 반납으로 UPDATE한 뒤 대여한다.
INSERT INTO rental (member_id, book_id, rented_at, due_at)
VALUES (11, 4, '2026-12-12', '2026-12-26');

-- [B2-5] 올바른 순서로 고친 예: 회원을 먼저 넣고 대여를 넣으면 성공한다. (확인 후 ROLLBACK)
BEGIN TRANSACTION;
INSERT INTO member (id, name, email, joined_at)
VALUES (999, '신규회원', 'new@example.com', '2026-12-12');
INSERT INTO rental (member_id, book_id, rented_at, due_at)
VALUES (999, 1, '2026-12-12', '2026-12-26');
SELECT m.id AS member_id, m.name, r.book_id, r.rented_at, r.status
FROM rental AS r
INNER JOIN member AS m ON m.id = r.member_id
WHERE m.id = 999;
ROLLBACK;

-- [B2-6] FK 검사를 끄면 없는 회원의 대여도 들어간다. foreign_key_check로 깨진 행을 찾는다. (확인 후 ROLLBACK)
-- [SQLite 전용] PRAGMA. foreign_keys는 트랜잭션 안에서 바꿀 수 없어 BEGIN 전에 끈다.
PRAGMA foreign_keys = OFF;
BEGIN TRANSACTION;
INSERT INTO rental (member_id, book_id, rented_at, due_at)
VALUES (999, 1, '2026-12-12', '2026-12-26');
PRAGMA foreign_key_check;
ROLLBACK;
PRAGMA foreign_keys = ON;

-- ---------- B3. 미니 리포트: 핵심 지표 3개 ----------

-- [B3-1] 지표 1. 월별 대여 건수 추이: 이용량이 늘고 있는가? (12월은 12일까지의 값)
-- 날짜를 'YYYY-MM-DD' 문자열로 저장하므로 앞 7글자가 연-월이다. SUBSTR은 SQLite/MySQL/PostgreSQL에서 동작하지만,
-- MySQL/PostgreSQL의 DATE 타입에는 DATE_FORMAT / TO_CHAR를 쓰는 편이 좋다.
SELECT SUBSTR(rented_at, 1, 7) AS rental_month,
       COUNT(*)                  AS rental_count,
       COUNT(DISTINCT member_id) AS active_members
FROM rental
GROUP BY SUBSTR(rented_at, 1, 7)
ORDER BY rental_month;

-- [B3-2] 지표 2. 인기 도서 TOP 5: 추가로 구매할 책은 무엇인가? (동점은 공동 순위, 5위 동점은 모두 포함)
SELECT popularity_rank, title, category_name, rental_count
FROM (
    SELECT b.id, b.title, c.name AS category_name,
           COUNT(*) AS rental_count,
           RANK() OVER (ORDER BY COUNT(*) DESC) AS popularity_rank
    FROM rental AS r
    INNER JOIN book     AS b ON b.id = r.book_id
    INNER JOIN category AS c ON c.id = b.category_id
    GROUP BY b.id, b.title, c.name
) AS ranked
WHERE popularity_rank <= 5
ORDER BY popularity_rank, id;

-- [B3-3] 지표 3. 회원별 연체율: 반납 알림이 필요한 회원은 누구인가?
-- 연체 = 늦게 반납했거나(returned_at > due_at), 기한이 지났는데 아직 미반납(기준일 2026-12-12)
SELECT m.name,
       COUNT(*) AS rental_count,
       SUM(CASE WHEN COALESCE(r.returned_at, '2026-12-12') > r.due_at THEN 1 ELSE 0 END) AS overdue_count,
       ROUND(100.0 * SUM(CASE WHEN COALESCE(r.returned_at, '2026-12-12') > r.due_at THEN 1 ELSE 0 END)
             / COUNT(*), 1) AS overdue_rate_pct
FROM rental AS r
INNER JOIN member AS m ON m.id = r.member_id
GROUP BY m.id, m.name
HAVING SUM(CASE WHEN COALESCE(r.returned_at, '2026-12-12') > r.due_at THEN 1 ELSE 0 END) > 0
ORDER BY overdue_rate_pct DESC, m.id;
