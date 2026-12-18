-- Q9: Who reports to whom? Show every employee with their manager's name.
-- Grain of the result: one row = one employee, with the name of their manager

SELECT e.FirstName || ' ' || e.LastName AS employee,
       e.Title,
       m.FirstName || ' ' || m.LastName AS manager
FROM raw.Employee e
LEFT JOIN raw.Employee m ON m.EmployeeId = e.ReportsTo
ORDER BY e.EmployeeId;

-- Check: the self-join must keep one row per employee (8),
-- and exactly one employee has no manager
SELECT COUNT(*)                                        AS rows,
       COUNT(*) FILTER (WHERE m.EmployeeId IS NULL)    AS without_manager
FROM raw.Employee e
LEFT JOIN raw.Employee m ON m.EmployeeId = e.ReportsTo;
