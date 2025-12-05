-- ========================================
-- VISTAS
-- ========================================

-- 1. Vista de países con alto PIB per cápita
CREATE VIEW PaisesAltoPIBPerCapita AS
SELECT 
    c.Name AS Pais,
    c.Code AS Codigo,
    e.GDP,
    c.Population AS Poblacion,
    ROUND(e.GDP / c.Population, 2) AS PIB_PerCapita
FROM Country c
JOIN Economy e ON c.Code = e.Country
WHERE c.Population > 0 
    AND e.GDP IS NOT NULL
    AND (e.GDP / c.Population) > 20000
ORDER BY PIB_PerCapita DESC;


-- 2. Vista de ciudades costeras
CREATE VIEW CiudadesCosteras AS
SELECT DISTINCT
    ci.Name AS Ciudad,
    ci.Country AS Codigo_Pais,
    co.Name AS Pais,
    ci.Province AS Provincia,
    ci.Population AS Poblacion,
    COALESCE(l.Sea, loc.Sea) AS Mar
FROM City ci
JOIN Country co ON ci.Country = co.Code
LEFT JOIN located l ON ci.Name = l.City 
    AND ci.Province = l.Province 
    AND ci.Country = l.Country
LEFT JOIN locatedOn lon ON ci.Name = lon.City 
    AND ci.Province = lon.Province 
    AND ci.Country = lon.Country
LEFT JOIN islandIn ii ON lon.Island = ii.Island
LEFT JOIN (
    SELECT City, Province, Country, Sea
    FROM located
    WHERE Sea IS NOT NULL
) loc ON ci.Name = loc.City 
    AND ci.Province = loc.Province 
    AND ci.Country = loc.Country
WHERE l.Sea IS NOT NULL 
    OR loc.Sea IS NOT NULL 
    OR ii.Sea IS NOT NULL;


-- 3. Vista de países con múltiples continentes
CREATE VIEW PaisesMultiplesContinentes AS
SELECT 
    c.Name AS Pais,
    c.Code AS Codigo,
    COUNT(DISTINCT e.Continent) AS Num_Continentes,
    STRING_AGG(e.Continent, ', ') AS Continentes
FROM Country c
JOIN encompasses e ON c.Code = e.Country
GROUP BY c.Name, c.Code
HAVING COUNT(DISTINCT e.Continent) > 1
ORDER BY Num_Continentes DESC;


-- ========================================
-- FUNCIONES
-- ========================================

-- 4. Función: calcular crecimiento poblacional anual
CREATE OR REPLACE FUNCTION calcular_crecimiento_anual(
    p_pais VARCHAR(4),
    p_anio_inicial DECIMAL,
    p_anio_final DECIMAL
) RETURNS DECIMAL AS $$
DECLARE
    v_pob_inicial DECIMAL;
    v_pob_final DECIMAL;
    v_anios DECIMAL;
    v_crecimiento DECIMAL;
BEGIN
    -- Obtener población inicial
    SELECT Population INTO v_pob_inicial
    FROM Countrypops
    WHERE Country = p_pais AND Year = p_anio_inicial;
    
    -- Obtener población final
    SELECT Population INTO v_pob_final
    FROM Countrypops
    WHERE Country = p_pais AND Year = p_anio_final;
    
    -- Validar que se encontraron ambos datos
    IF v_pob_inicial IS NULL OR v_pob_final IS NULL THEN
        RETURN NULL;
    END IF;
    
    -- Calcular años transcurridos
    v_anios := p_anio_final - p_anio_inicial;
    
    -- Evitar división por cero
    IF v_anios = 0 OR v_pob_inicial = 0 THEN
        RETURN 0;
    END IF;
    
    -- Calcular tasa de crecimiento anual promedio
    v_crecimiento := ((v_pob_final - v_pob_inicial) / v_pob_inicial / v_anios) * 100;
    
    RETURN ROUND(v_crecimiento, 4);
END;
$$ LANGUAGE plpgsql;


-- 5. Función: distancia aproximada entre dos ciudades (fórmula de Haversine)
CREATE OR REPLACE FUNCTION distancia_entre_ciudades(
    p_ciudad1 VARCHAR(50),
    p_pais1 VARCHAR(4),
    p_provincia1 VARCHAR(50),
    p_ciudad2 VARCHAR(50),
    p_pais2 VARCHAR(4),
    p_provincia2 VARCHAR(50)
) RETURNS DECIMAL AS $$
DECLARE
    v_lat1 DECIMAL;
    v_lon1 DECIMAL;
    v_lat2 DECIMAL;
    v_lon2 DECIMAL;
    v_radio_tierra DECIMAL := 6371; -- Radio de la Tierra en km
    v_dlat DECIMAL;
    v_dlon DECIMAL;
    v_a DECIMAL;
    v_c DECIMAL;
    v_distancia DECIMAL;
BEGIN
    -- Obtener coordenadas de la primera ciudad
    SELECT Latitude, Longitude INTO v_lat1, v_lon1
    FROM City
    WHERE Name = p_ciudad1 
        AND Country = p_pais1 
        AND Province = p_provincia1;
    
    -- Obtener coordenadas de la segunda ciudad
    SELECT Latitude, Longitude INTO v_lat2, v_lon2
    FROM City
    WHERE Name = p_ciudad2 
        AND Country = p_pais2 
        AND Province = p_provincia2;
    
    -- Validar que se encontraron ambas ciudades
    IF v_lat1 IS NULL OR v_lon1 IS NULL OR v_lat2 IS NULL OR v_lon2 IS NULL THEN
        RETURN NULL;
    END IF;
    
    -- Convertir grados a radianes
    v_lat1 := RADIANS(v_lat1);
    v_lon1 := RADIANS(v_lon1);
    v_lat2 := RADIANS(v_lat2);
    v_lon2 := RADIANS(v_lon2);
    
    -- Fórmula de Haversine
    v_dlat := v_lat2 - v_lat1;
    v_dlon := v_lon2 - v_lon1;
    
    v_a := POWER(SIN(v_dlat/2), 2) + 
           COS(v_lat1) * COS(v_lat2) * POWER(SIN(v_dlon/2), 2);
    v_c := 2 * ATAN2(SQRT(v_a), SQRT(1-v_a));
    v_distancia := v_radio_tierra * v_c;
    
    RETURN ROUND(v_distancia, 2);
END;
$$ LANGUAGE plpgsql;


-- ========================================
-- PROCEDIMIENTOS
-- ========================================

-- 6. Procedimiento: insertar una ciudad con validación
CREATE OR REPLACE PROCEDURE insertar_ciudad(
    p_nombre VARCHAR(50),
    p_pais VARCHAR(4),
    p_provincia VARCHAR(50),
    p_poblacion DECIMAL,
    p_latitud DECIMAL,
    p_longitud DECIMAL,
    p_elevacion DECIMAL DEFAULT NULL
) AS $$
BEGIN
    -- Validar que el país existe
    IF NOT EXISTS (SELECT 1 FROM Country WHERE Code = p_pais) THEN
        RETURN; 
    END IF;
    
    -- Validar que la provincia existe en ese país
    IF NOT EXISTS (SELECT 1 FROM Province WHERE Name = p_provincia AND Country = p_pais) THEN
        RETURN; 
    END IF;
    
    -- Validar población no negativa
    IF p_poblacion < 0 THEN
        RETURN; 
    END IF;
    
    -- Validar latitud
    IF p_latitud < -90 OR p_latitud > 90 THEN
        RETURN; 
    END IF;
    
    -- Validar longitud
    IF p_longitud < -180 OR p_longitud > 180 THEN
        RETURN; 
    END IF;
    
    -- Validar que la ciudad no exista ya
    IF EXISTS (SELECT 1 FROM City WHERE Name = p_nombre AND Country = p_pais AND Province = p_provincia) THEN
        RETURN; 
    END IF;
    
    -- Insertar la ciudad
    INSERT INTO City (Name, Country, Province, Population, Latitude, Longitude, Elevation)
    VALUES (p_nombre, p_pais, p_provincia, p_poblacion, p_latitud, p_longitud, p_elevacion);
    
    
    RETURN;
END;
$$ LANGUAGE plpgsql;


-- ========================================
-- TRIGGERS
-- ========================================

-- 7. Trigger: prevenir población negativa

-- Primero crear la función del trigger
CREATE OR REPLACE FUNCTION validar_poblacion_positiva()
RETURNS TRIGGER AS $$
BEGIN
    -- Validar población en tabla Country
    IF TG_TABLE_NAME = 'country' THEN
        IF NEW.Population < 0 THEN
            NEW.Population := NULL; 
        END IF;
    END IF;
    
    -- Validar población en tabla City
    IF TG_TABLE_NAME = 'city' THEN
        IF NEW.Population < 0 THEN
            NEW.Population := NULL;
        END IF;
    END IF;
    
    -- Validar población en tabla Province
    IF TG_TABLE_NAME = 'province' THEN
        IF NEW.Population < 0 THEN
            NEW.Population := NULL; 
        END IF;
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Crear triggers para cada tabla
CREATE TRIGGER trigger_validar_poblacion_country
BEFORE INSERT OR UPDATE ON Country
FOR EACH ROW
EXECUTE FUNCTION validar_poblacion_positiva();

CREATE TRIGGER trigger_validar_poblacion_city
BEFORE INSERT OR UPDATE ON City
FOR EACH ROW
EXECUTE FUNCTION validar_poblacion_positiva();

CREATE TRIGGER trigger_validar_poblacion_province
BEFORE INSERT OR UPDATE ON Province
FOR EACH ROW
EXECUTE FUNCTION validar_poblacion_positiva();


-- ========================================
-- CONSULTAS
-- ========================================

-- 1. Países que NO tienen litoral (sin acceso al mar)
SELECT 
    c.Name AS Pais,
    c.Code AS Codigo,
    c.Area AS Area_km2,
    c.Population AS Poblacion
FROM Country c
WHERE NOT EXISTS (
    SELECT 1 
    FROM geo_Sea gs 
    WHERE gs.Country = c.Code
)
ORDER BY c.Name;


-- 2. Ríos que pasan por más de un país
SELECT 
    r.Name AS Rio,
    r.Length AS Longitud_km,
    COUNT(DISTINCT gr.Country) AS Num_Paises,
    STRING_AGG(DISTINCT co.Name, ', ' ORDER BY co.Name) AS Paises
FROM River r
JOIN geo_River gr ON r.Name = gr.River
JOIN Country co ON gr.Country = co.Code
GROUP BY r.Name, r.Length
HAVING COUNT(DISTINCT gr.Country) > 1
ORDER BY Num_Paises DESC, r.Length DESC;


-- 3. Continentes con mayor densidad poblacional
SELECT 
    cont.Name AS Continente,
    cont.Area AS Area_km2,
    SUM(c.Population * e.Percentage / 100) AS Poblacion_Total,
    ROUND(SUM(c.Population * e.Percentage / 100) / cont.Area, 2) AS Densidad_Poblacional
FROM Continent cont
JOIN encompasses e ON cont.Name = e.Continent
JOIN Country c ON e.Country = c.Code
WHERE cont.Area > 0
GROUP BY cont.Name, cont.Area
ORDER BY Densidad_Poblacional DESC;


