-- Auto-assign function with SECURITY DEFINER to bypass RLS
-- This allows customer role to find available specialists
-- Supports subcategories: falls back to parent category skills
-- Supports categories without skills: any specialist is eligible

CREATE OR REPLACE FUNCTION auto_assign_task(p_task_id INT, p_category_id INT)
RETURNS TABLE(employee_id INT, user_id INT)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_effective_category_id INT;
  v_has_skills BOOLEAN;
BEGIN
  -- Determine effective category for skill matching:
  -- 1. Use current category if it has required skills
  -- 2. Otherwise fall back to parent category
  -- 3. If parent also has none, v_has_skills = FALSE → any specialist

  v_effective_category_id := p_category_id;

  SELECT EXISTS(
    SELECT 1 FROM category_required_skills crs
    WHERE crs.category_id = p_category_id
  ) INTO v_has_skills;

  IF NOT v_has_skills THEN
    -- Try parent category
    SELECT tc.parent_category_id INTO v_effective_category_id
    FROM task_categories tc
    WHERE tc.category_id = p_category_id
      AND tc.parent_category_id IS NOT NULL;

    IF v_effective_category_id IS NOT NULL THEN
      SELECT EXISTS(
        SELECT 1 FROM category_required_skills crs
        WHERE crs.category_id = v_effective_category_id
      ) INTO v_has_skills;
    END IF;
  END IF;

  IF v_has_skills THEN
    -- Skill-based assignment: find specialists with ALL required skills
    RETURN QUERY
    WITH required AS (
      SELECT crs.skill_id, crs.required_level
      FROM category_required_skills crs
      WHERE crs.category_id = v_effective_category_id
    ),
    qualified_specialists AS (
      SELECT es.employee_id,
             e.user_id,
             COUNT(DISTINCT r.skill_id) AS matched_skills
      FROM employee_skills es
      JOIN required r ON r.skill_id = es.skill_id
                     AND es.proficiency_level >= r.required_level
      JOIN employees e ON e.employee_id = es.employee_id
      JOIN users u ON u.user_id = e.user_id AND u.is_active = TRUE
      JOIN user_roles ur ON ur.user_id = e.user_id
      JOIN roles ro ON ro.role_id = ur.role_id AND ro.role_name = 'it_specialist'
      GROUP BY es.employee_id, e.user_id
      HAVING COUNT(DISTINCT r.skill_id) = (SELECT COUNT(*) FROM required)
    ),
    load AS (
      SELECT qs.employee_id,
             qs.user_id,
             qs.matched_skills,
             COALESCE(active.cnt, 0) AS active_tasks
      FROM qualified_specialists qs
      LEFT JOIN (
        SELECT al.executor_id, COUNT(*) AS cnt
        FROM assignment_log al
        JOIN tasks t ON t.task_id = al.task_id
        JOIN status_history sh ON sh.task_id = t.task_id
        WHERE al.unassigned_at IS NULL
          AND sh.history_id = (
            SELECT MAX(sh2.history_id)
            FROM status_history sh2
            WHERE sh2.task_id = t.task_id
          )
          AND sh.status_id NOT IN (
            SELECT s.status_id FROM statuses s WHERE s.status_name = 'closed'
          )
        GROUP BY al.executor_id
      ) active ON active.executor_id = qs.employee_id
    )
    SELECT l.employee_id, l.user_id
    FROM load l
    ORDER BY l.active_tasks ASC, l.employee_id ASC
    LIMIT 1;
  ELSE
    -- No required skills: assign to any active IT specialist with least load
    RETURN QUERY
    WITH all_specialists AS (
      SELECT e.employee_id, e.user_id
      FROM employees e
      JOIN users u ON u.user_id = e.user_id AND u.is_active = TRUE
      JOIN user_roles ur ON ur.user_id = e.user_id
      JOIN roles ro ON ro.role_id = ur.role_id AND ro.role_name = 'it_specialist'
    ),
    load AS (
      SELECT asp.employee_id,
             asp.user_id,
             COALESCE(active.cnt, 0) AS active_tasks
      FROM all_specialists asp
      LEFT JOIN (
        SELECT al.executor_id, COUNT(*) AS cnt
        FROM assignment_log al
        JOIN tasks t ON t.task_id = al.task_id
        JOIN status_history sh ON sh.task_id = t.task_id
        WHERE al.unassigned_at IS NULL
          AND sh.history_id = (
            SELECT MAX(sh2.history_id)
            FROM status_history sh2
            WHERE sh2.task_id = t.task_id
          )
          AND sh.status_id NOT IN (
            SELECT s.status_id FROM statuses s WHERE s.status_name = 'closed'
          )
        GROUP BY al.executor_id
      ) active ON active.executor_id = asp.employee_id
    )
    SELECT l.employee_id, l.user_id
    FROM load l
    ORDER BY l.active_tasks ASC, l.employee_id ASC
    LIMIT 1;
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION auto_assign_task(INT, INT) TO asuz_app;
GRANT EXECUTE ON FUNCTION auto_assign_task(INT, INT) TO role_customer;
GRANT EXECUTE ON FUNCTION auto_assign_task(INT, INT) TO role_it_head;
GRANT EXECUTE ON FUNCTION auto_assign_task(INT, INT) TO role_it_specialist;
GRANT EXECUTE ON FUNCTION auto_assign_task(INT, INT) TO role_enterprise_admin;
