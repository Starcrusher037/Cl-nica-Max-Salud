
--PACKAGE  
CREATE OR REPLACE PACKAGE pkg_multa_moroso IS
    --declaracion de variables globales y funcion para obtencion de descuento.
    g_valor_multa        NUMBER;
    g_valor_dscto_multa  NUMBER;
    
    FUNCTION fn_obtener_descuento (
        p_edad NUMBER
    ) RETURN NUMBER;

    PROCEDURE sp_insertar_morosos(
        p_pac_run IN pago_moroso.pac_run%TYPE,
        p_pac_dv_run IN pago_moroso.pac_dv_run%TYPE,
        p_pac_nombre IN pago_moroso.pac_nombre%TYPE,
        p_ate_id IN pago_moroso.ate_id%TYPE,
        p_fecha_venc_pago IN pago_moroso.fecha_venc_pago%TYPE,
        p_fecha_pago IN pago_moroso.fecha_pago%TYPE,
        p_dias_morosidad IN pago_moroso.dias_morosidad%TYPE,
        p_especialidad_atencion IN pago_moroso.especialidad_atencion%TYPE,
        p_costo_atencion IN pago_moroso.costo_atencion%TYPE,
        p_monto_multa IN pago_moroso.monto_multa%TYPE,
        p_observacion IN pago_moroso.observacion%TYPE
    );
    
    
END pkg_multa_moroso;
/

--CUERPO DEL PACKAGE
CREATE OR REPLACE PACKAGE BODY pkg_multa_moroso IS

        PROCEDURE sp_insertar_morosos(
    p_pac_run                 IN pago_moroso.pac_run%TYPE,
    p_pac_dv_run              IN pago_moroso.pac_dv_run%TYPE,
    p_pac_nombre              IN pago_moroso.pac_nombre%TYPE,
    p_ate_id                  IN pago_moroso.ate_id%TYPE,
    p_fecha_venc_pago         IN pago_moroso.fecha_venc_pago%TYPE,
    p_fecha_pago              IN pago_moroso.fecha_pago%TYPE,
    p_dias_morosidad          IN pago_moroso.dias_morosidad%TYPE,
    p_especialidad_atencion   IN pago_moroso.especialidad_atencion%TYPE,
    p_costo_atencion          IN pago_moroso.costo_atencion%TYPE,
    p_monto_multa             IN pago_moroso.monto_multa%TYPE,
    p_observacion             IN pago_moroso.observacion%TYPE
)
IS
BEGIN

    INSERT INTO pago_moroso (
        pac_run,
        pac_dv_run,
        pac_nombre,
        ate_id,
        fecha_venc_pago,
        fecha_pago,
        dias_morosidad,
        especialidad_atencion,
        costo_atencion,
        monto_multa,
        observacion
    )
    VALUES (
        p_pac_run,
        p_pac_dv_run,
        p_pac_nombre,
        p_ate_id,
        p_fecha_venc_pago,
        p_fecha_pago,
        p_dias_morosidad,
        p_especialidad_atencion,
        p_costo_atencion,
        p_monto_multa,
        p_observacion
    );
END sp_insertar_morosos;
    


   /*FUNCION QUE RECIBE UN PARAMETRO(EDAD) Y SI ESTA ES MAYOR A 70 DEVUELVE EL PORCENTAJE CORRESPONDIENTE DE ACUERDO A LA TABLA
   "porc_descto_3ra_edad" EN CASO DE NO COINCIDIR Y PASAR EL IF SE CONTROLA CON NVL Y DEVUELVE 0*/
       FUNCTION fn_obtener_descuento(p_edad NUMBER) 
        RETURN NUMBER 
        IS
        v_porcentaje porc_descto_3ra_edad.porcentaje_descto%TYPE := 0;
     BEGIN
        IF p_edad > 70 THEN
            SELECT porcentaje_descto
            INTO v_porcentaje
            FROM porc_descto_3ra_edad
            WHERE p_edad BETWEEN anno_ini AND anno_ter;
        END IF;

        RETURN NVL(v_porcentaje,0);

        --CONTROL DE EXCEPCIONES.
        EXCEPTION
            WHEN NO_DATA_FOUND THEN RETURN 0;
            WHEN TOO_MANY_ROWS THEN RETURN 0;
            WHEN OTHERS THEN RETURN 0;
    END fn_obtener_descuento;
        

END pkg_multa_moroso;
/

--CREACION DE TRIGGER PARA CONTROLAR POSIBLE ERROR EN CALCULO DE MULTA
CREATE OR REPLACE TRIGGER trg_validar_multa
BEFORE INSERT ON pago_moroso
FOR EACH ROW
BEGIN
    IF :NEW.monto_multa < 0 THEN
        RAISE_APPLICATION_ERROR(-20001, 'La multa no puede ser negativa');
    END IF;
END;
/


--FUNCION ALMACENADA PARA OBTENER LA ESPECIALIDAD DE LA ATENCION 
CREATE OR REPLACE FUNCTION fn_obtener_especialidad(p_ate_id NUMBER)
RETURN VARCHAR2
IS
   v_especialidad VARCHAR2(50);
BEGIN
   SELECT e.nombre
   INTO v_especialidad
   FROM especialidad e
   JOIN medico m ON e.esp_id = m.esp_id
   JOIN atencion a ON m.med_run = a.med_run
   WHERE a.ate_id = p_ate_id;

   RETURN v_especialidad;

EXCEPTION
   WHEN NO_DATA_FOUND THEN RETURN 'NO DEFINIDA';
   WHEN OTHERS THEN 
        DBMS_OUTPUT.PUT_LINE('Error en fn_obtener_especialidad: ' || SQLERRM);
        RETURN 'ERROR AL OBTENER';
END;
/



/*PROCEDIMMIENTO ALMACENADO EN EL CUAL SE OBTENDRÁ LA INFORMACION DEL CLIENTE Y SE CALCULARAN LOS DATOS DE LA MULTA Y DESCUENTOS
ESTO SE LLEVARÁ A CABO UTILIZANDO LAS FUNCIONES Y PROCEDIMIENTOS ANTERIORMENTE CREADOS. ADEMÁS SE INSERTARAN LOS DATOS EN LA TABLA PAGO_MOROSO*/
CREATE OR REPLACE PROCEDURE sp_generar_pago_moroso
    IS   
        v_anio_pasado NUMBER(4);
    
        --DECLARACION DE RECORD
        TYPE r_multa IS RECORD (
            especialidad  VARCHAR2(50),
            multa_diaria  NUMBER(7)
        );
    
        --DECLARACION DEL CURSOR
        CURSOR c_pacientes IS
            SELECT
                p.pac_run,p.dv_run,p.pnombre,p.snombre,p.apaterno,p.amaterno,
                a.ate_id,pa.fecha_venc_pago,pa.fecha_pago,p.fecha_nacimiento,a.costo,a.fecha_atencion
            FROM paciente p
            INNER JOIN atencion a ON p.pac_run = a.pac_run
            INNER JOIN pago_atencion pa ON a.ate_id = pa.ate_id
            WHERE EXTRACT(YEAR FROM pa.fecha_pago) = v_anio_pasado AND
                (pa.fecha_pago-pa.fecha_venc_pago)>0;
                
            
        --VARIABLES PARA MANIPULACION DE DATOS  
        v_reg_pac c_pacientes%ROWTYPE;    
        v_fecha_proceso DATE := SYSDATE;    
        v_nom_completo VARCHAR(50);
        v_dias_moro pago_moroso.dias_morosidad%TYPE;
        v_edad_pac NUMBER(2);
        v_especialidad especialidad.nombre%TYPE;
        v_observaciones pago_moroso.observacion%TYPE;
        
        --VARIABLES PARA CALCULO DE VALOR MULTA
        v_monto_multa  pago_moroso.monto_multa%TYPE;
        v_encontrado   BOOLEAN ;
    
         --DECLARACION DEL ARRAY Y SU VARIABLE PARA ALMACENAMIENTO
        TYPE t_multas IS VARRAY(9) OF r_multa;
        v_multas t_multas := t_multas();
        
        
    BEGIN
        EXECUTE IMMEDIATE 'TRUNCATE TABLE pago_moroso';
        v_anio_pasado := (EXTRACT(YEAR FROM SYSDATE)-1);
        
        --CARGA DE VALORES AL VARRAY
        v_multas.EXTEND(9);
        v_multas(1) := r_multa('Medicina General', 1200);
        v_multas(2) := r_multa('Traumatologia', 1300);
        v_multas(3) := r_multa('Neurologia', 1700);
        v_multas(4) := r_multa('Pediatria', 1700);
        v_multas(5) := r_multa('Oftalmologia', 1900);
        v_multas(6) := r_multa('Geriatria', 1100);
        v_multas(7) := r_multa('Ginecologia', 2000);
        v_multas(8) := r_multa('Gastroenterologia', 2000);
        v_multas(9) := r_multa('Dermatologia', 2300);
        
        
        OPEN c_pacientes;
        --INICIO BLOQUE LOOP 
        LOOP
    
           FETCH c_pacientes INTO v_reg_pac;
           EXIT WHEN c_pacientes%NOTFOUND;
         BEGIN               
            v_monto_multa := 0;
            v_nom_completo := v_reg_pac.pnombre||' '||v_reg_pac.snombre||' '||v_reg_pac.apaterno||' '||v_reg_pac.amaterno;
            v_dias_moro := (v_reg_pac.fecha_pago - v_reg_pac.fecha_venc_pago);
                           
           --CALCULO DE LA EDAD DEL PACIENTE A LA FECHA DE ATENCION DE LA CONSULTA
           v_edad_pac := TRUNC(MONTHS_BETWEEN(v_reg_pac.fecha_atencion,v_reg_pac.fecha_nacimiento)/12); 
                                                                                                
           
           --OBTENCION DEL PORCENTAJE DE DESCUENTO Y ESPECIALIDAD
         pkg_multa_moroso.g_valor_dscto_multa := pkg_multa_moroso.fn_obtener_descuento(v_edad_pac);
         v_especialidad := fn_obtener_especialidad(v_reg_pac.ate_id);
           
          --OBTENCION DEL VALOR DE LA MULTA    
           v_encontrado := FALSE;
           FOR i IN 1 .. v_multas.COUNT LOOP            
               IF UPPER(v_multas(i).especialidad) = UPPER(v_especialidad) THEN
                   v_monto_multa := v_multas(i).multa_diaria;
                   v_encontrado := TRUE;
                   EXIT;
               END IF;
           END LOOP;
           
           v_monto_multa := ROUND(v_monto_multa * v_dias_moro);
           pkg_multa_moroso.g_valor_multa := v_monto_multa;
           
           /*APLICACION DE DESCUENTO TERCERA EDAD. SI HAY DSCTO REALIZA LA MULTIPLICACION DE LA MULTA POR EL % DE DSCTO.
           ACTUALIZANDO EL VALOR A PAGAR DE LA MULTA.*/
           IF pkg_multa_moroso.g_valor_dscto_multa > 0 THEN 
            pkg_multa_moroso.g_valor_multa := ROUND(pkg_multa_moroso.g_valor_multa * (1-(pkg_multa_moroso.g_valor_dscto_multa / 100)));
           END IF;
           
           --ASIGNACION DE VALOR A LA VARIABLE OBSERVACIONES, PARA INSERTAR EN LA TABLA PAGO_MOROSOS, EN CASO QUE CORRESPONDA
           --INDICA EL PORCENTAJE DE DSCTO Y LA EDAD.
           v_observaciones := ' ';
           IF v_edad_pac > 70 THEN
                v_observaciones := 'El paciente tenía '|| v_edad_pac || 'años, a la fecha de atencion, porlo que se aplicó un '||
                pkg_multa_moroso.g_valor_dscto_multa|| '% de dscto a la multa';
           END IF;
           
        --INSERCION DE DATOS EN TABLA PAGO_MOROSO MEDIANTE UN PROCEDIMIENTO DEL PACKAGE
           pkg_multa_moroso.sp_insertar_morosos(v_reg_pac.pac_run,v_reg_pac.dv_run,v_nom_completo,v_reg_pac.ate_id, v_reg_pac.fecha_venc_pago,v_reg_pac.fecha_pago,
                        v_dias_moro,v_especialidad,v_reg_pac.costo,pkg_multa_moroso.g_valor_multa,v_observaciones);
           
            EXCEPTION
      WHEN OTHERS THEN
         DBMS_OUTPUT.PUT_LINE('Error procesando ATE_ID ' || v_reg_pac.ate_id ||' - ' || SQLERRM);
   
   END;
        END LOOP;
            
                COMMIT;
                DBMS_OUTPUT.PUT_LINE('SE INSERTARON REGISTROS CON EXITO');
           
           CLOSE c_pacientes;
           
    END sp_generar_pago_moroso;
/



--EJECUCION DE PROCEDIMIENTO PARA GENERAR EL LA INFORMACION DE LA TABLA PAGO_MOROSOS
EXEC sp_generar_pago_moroso;


--SELECT SIMPLE PARA VISUALIZACION DE LOS RESULTADOS INGRESADOS.
SELECT * 
FROM pago_moroso
ORDER BY 5;

