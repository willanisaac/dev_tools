# Disponibilizar servicio web por capas Domain, Infraestructure y Application

## Domain: Entity, Model y Mapper

Escribe una interfaz en #file:i${name_file}-request.entity.ts para enviar las siguiente estructura {{AQUI_LA_ESTRUCTURA}}

Luego, escribe una interfaz en #file:i${name_file}-response.entity.ts para recibir la siguiente estructura {{AQUI_LA_ESTRUCTURA}}

Luego, escribe un clase #file:i${name_file}-request.model.ts de propiedades publicas en nomenclatura camelCase que se corresponda con #file:i${name_file}-request.entity.ts y agrega un constructor publico, que reciba un interfaz "options" para recibir los datos en el constructor, la intefaz options debe ser igual a la entidad pero debe escribirse en el archivo de modelo.

Luego, repite el ejercicio para: #file:i${name_file}-response.entity.ts y #file:i${name_file}-response.model.ts

Luego, escribe 2 clases en #file:${name_file}.mapper.ts que implementen Mapper<#file:i${name_file}-request.entity.ts, #file:i${name_file}-request.model.ts> y Mapper<#file:i${name_file}-response.entity.ts, #file:i${name_file}-response.model.ts>

Luego Escribe un nuevo enum {{ENUM_NAME_CASE}} en el #file:${name_folder}.enum.ts agregando propiedades enum en mayusculas, para mensajes de error, entre otros string para mostrar mensajes mas adelante
ENDPOINT_BASE = {{ENDPOINT_BASE}}
ERROR_METODO='Consumo Error metodo web de {{METHOD_NAME}}'
ERROR_SERVIDOR='Consumo Error de servidor en metodo web de {{METHOD_NAME}}'
ERROR_PARAM='Error parametro requerido en {{METHOD_NAME}}'
ERROR_PARAM_INVALIDO='Error parametros invalidos en {{METHOD_NAME}}'

## Infraestructure: Adapter

Escribe una clase abstracta en #file:i${name_file}.adapter.ts con el metodo {{METHOD_NAME}}( {{PRIMITIVE_PARAMAS}}, request: #file:i${name_file}-request.entity.ts): Observable<RespuestaEntity<#file:i${name_file}-response.entity.ts>> y su implementacion con "implements" en ${name_file}.adapter.ts para consumir el metodo web {{WEB_VERB}} {{ENDPOINT_BASE}} y con headers = new HttpHeaders({}), la clase debe ser injectable con: @Injectable({ providedIn: 'root' })


## Application: Respostiory, Usecase, Interactor

Luego, Escribe una clase abstracta repository en #file:i${name_file}.repository.ts con un metodo {{METHOD_NAME}}( {{PRIMITIVE_PARAMAS}}, request: #file:i${name_file}-request.model.ts): Observable<#file:i${name_file}-response.model.ts> y su implementacion  con "implements" en #file:${name_file}.repository.ts la clase debe ser injectable con: @Injectable({ providedIn: 'root' }), crea un instacia para los mappers, injecta a #file:i${name_file}.adapter.ts, luego, transforma la entidad #file:i${name_file}-request.entity.ts a #file:i${name_file}-request.model.ts con el mapper correspondiente, luego ejecuta su metodo iadapter.{{METHOD_NAME}}( {{PRIMITIVE_PARAMAS}}, request: #file:i${name_file}-request.entity.ts): Observable<RespuestaEntity<#file:i${name_file}-response.entity.ts>>, controla errores si la propiedad '!respuesta.EsExitoso' es falso lanza error (enum.ERROR_METODO + respuesta.Codigo + respuesta.Mensaje ),y si el try falla lanzar error: enum.ERROR_SERVIDOR, cuando la ejecucion es exitosa mapear respuesta.Datos de #file:i${name_file}-response.entity.ts a #file:i${name_file}-response.model.ts, con el mapper correspondiente y retornar el modelo

Escribe una clase injectable @Injectable({ providedIn: 'root' }) en #file:${web_verb}-${name_file}.usecase.ts implementando Usecase<Param<{ {{PRIMITIVE_PARAMAS}} ; request:#file:${name_file}-request.model.ts }>, Observable<#file:i${name_file}-response.model.ts>>, injecta a irepository, en el metodo "execute" comprobar con "if" que param sea valido, caso contratrio lanza error ERROR_PARAM, comprobar si las propiedades de param.payload son validas caso contratrio lanza error: ERROR_PARAM_INVALIDO, si todo esta bien, ejecutar irepository.{{METHOD_NAME}} y retornar el modelo.

Escribe una clase abstracta en #file:i${name_file}.interactor.ts con el metodo {{METHOD_NAME}}( {{PRIMITIVE_PARAMAS}}, request: #file:i${name_file}-request.model.ts): Observable<#file:i${name_file}-response.model.ts> y su implementacion  con "implements" e injectable @Injectable({ providedIn: 'root' }) en #file:${name_file}.interactor.ts injecta el usecase #file:${web_verb}-${name_file}.usecase.ts y ejecuta usecase.execute(Param<{ {{PRIMITIVE_PARAMAS}} ; request:#file:${name_file}-request.model.ts }>) y retornar modelo Observable<#file:i${name_file}-response.model.ts>>
