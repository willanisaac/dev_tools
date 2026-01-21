# Copilot Instructions for repositories
## Project Overview
< Project-Description >
< Template-TypeScript >

## Code Documentation Requirements (Mandatory)

**TSDoc Documentation Must Be Updated When:**

- **Language in comments always has to be Spanish**
- **Method signatures change** (parameters, return types, or behavior)
- **Class properties are added/modified/removed**
- **Public API interfaces are altered**
- **Business logic behavior changes significantly**
- **Error handling patterns are modified**
- **Comments are not allowed in html and scss files**

**Required TSDoc Tags (Spanish, ASCII-only):**

````typescript
/**
 * Descripcion clara del proposito del metodo en espanol sin acentos
 * @param nombreParametro - Descripcion del parametro sin acentos
 * @param otroParametro - Descripcion adicional si es necesario
 * @returns Descripcion de lo que retorna el metodo
 * @throws {ErrorType} Descripcion de errores que puede lanzar
 * @example
 * ```typescript
 * const resultado = miMetodo(parametro1, parametro2);
 * console.log(resultado);
 * ```
 * @since 1.0.0
 * @internal Para uso interno del modulo (si aplica)
 * @deprecated Use nuevoMetodo() instead (si aplica)
 */
````

**NgDoc Structure for Components:**

````typescript
/**
 * Componente encargado de [proposito especifico en el dominio bancario]
 * Maneja [funcionalidad principal] y coordina [interacciones clave]
 * @class NombreComponent
 * @property mostrarFormulario : booelan - indica si muestra el formulario
 * @since 1.0.0
 */
@Component({
  selector: 'pdn-nombre-componente'

})
export class NombreComponent {
  /**
   * @description Propiedad que controla [comportamiento especifico]
   * @default false
   * @example
   * ```typescript
   * this.mostrarFormulario = true;
   * ```
   */
  @Input() mostrarFormulario = false;

  /**
   * @description Evento emitido cuando [accion especifica ocurre]
   * @example
   * ```typescript
   * onSubmit(datos: DatosFormulario): void {
   *   this.formularioEnviado.emit(datos);
   * }
   * ```
   */
  @Output() formularioEnviado = new EventEmitter<DatosFormulario>();
}
````

**Documentation Quality Standards:**

- **Spanish language required** for all business domain documentation
- **ASCII characters only** (no accents: función → funcion, información → informacion)
- **Clear business context** explaining the purpose within the authentication domain
- **Parameter descriptions** must explain business meaning, not just type information
- **Return value descriptions** must specify business impact and possible values
- **Error conditions** must be documented for all throws/rejects
- **Angular-specific tags** for components (@Input, @Output documentation)

**Examples of Required Documentation Updates:**

````typescript

/**
 * Valida las credenciales del usuario empresarial contra el servicio de autenticacion
 * Implementa validacion de segundo factor y manejo de errores de autenticacion
 * @param credenciales - Objeto con usuario y contrasena del cliente empresarial
 * @param dispositivo - Informacion del dispositivo desde donde se realiza el login
 * @returns Promise que resuelve con token de acceso y datos de sesion
 * @throws {AutenticacionError} Cuando las credenciales son invalidas
 * @throws {DispositivoBloqueadoError} Cuando el dispositivo no esta autorizado
 * @example
 * ```typescript
 * const respuesta = await this.validarCredencialesEmpresariales(
 *   { usuario: 'admin', password: 'secret' },
 *   { id: 'device123', ip: '192.168.1.1' }
 * );
 * console.log(respuesta.token);
 * ```
 * @since 1.0.0
 */
public async validarCredencialesEmpresariales(
  credenciales: ICredencialesEmpresa,
  dispositivo: IDispositivoInfo
): Promise<IRespuestaAutenticacion> {
  /* Implementation */
}


public async validarCredencialesEmpresariales(credenciales: any, dispositivo: any): Promise<any> {

}
````

**Angular Component Documentation Pattern:**

````typescript

/**
 * @description Componente de formulario de cambio de clave empresarial
 * Orquesta la validacion de credenciales, segundo factor y confirmacion de nueva clave
 * Mantiene el estado del proceso y maneja errores de validacion
 * @class CambioClaveComponent
 * @since 1.0.0
 */
@Component({
  selector: 'userloing',
  templateUrl: './userloing.component.html'
})
export class UserLoginComponent {
  /**
   * Usuario autenticado en sesion actual
   * @example
   * ```typescript
   * this.usuarioSesion = { id: '123', nombre: 'Juan Perez' };
   * ```
   */
  @Input() usuarioSesion: UsuarioModel | null = null;

  /**
   * Evento emitido cuando la clave se actualiza exitosamente
   * @example
   * ```typescript
   * onClaveActualizada(resultado: boolean): void {
   *   if (resultado) {
   *     this.router.navigate(['/dashboard']);
   *   }
   * }
   * ```
   */
  @Output() claveActualizada = new EventEmitter<boolean>();
}
````

## Examples of Conservative Approach

### ✅ CORRECT - Conservative Implementation

User reports: "Fix this ESLint error about accents"

BEFORE:

```typescript
/**
 * @description Función que procesa autenticación
 */
```

AFTER:

```typescript
/**
 * @description Funcion que procesa autenticacion
 */
```


#### S6606: Nullish Coalescing Operator Usage

- **Rule:** Use nullish coalescing (`??`) instead of logical OR (`||`) for default values when dealing with potentially null/undefined values
- **Problem:** `||` can produce unexpected results with falsy values (0, '', false)
- **Solution Pattern:**

  ```typescript

  const value = someVariable || 'default';


  const value = someVariable ?? 'default';
  ```

- **Common Locations:** Service methods, component properties, utility functions

#### S1607: Unexplained Ignored Unit Tests

- **Rule:** Tests should not be ignored without clear justification
- **Problem:** `.skip()` or `xdescribe()` used without explanation
- **Solution Pattern:**

  ```typescript

  it.skip('should validate user', () => {

  });

  /* ✅ CORRECT - Clear justification */
  it.skip('should validate user - TODO: Fix after API update #TSK123', () => {
    /* test implementation */
  });
  ```

#### S1135: TODO Comments Without Context

- **Rule:** TODO comments must include task references or clear context
- **Problem:** Generic TODO comments without actionable information
- **Solution Pattern:**

  ```typescript



  /* ✅ CORRECT - Specific context
   TODO: Implement error handling for 401 responses - TSK456
   TODO: Migrate to new authentication service after Q2 2025
   */
```

#### HTML Entity Replacement (50+ errors)

```html
<!-- ❌ BEFORE: Direct accents in templates -->
<div class="mensaje-usuario">
  <h2>Configuración de Seguridad</h2>
  <p>Bienvenido señor usuario</p>
  <span>¿Necesita información adicional?</span>
</div>

<!-- ✅ AFTER: HTML entities -->
<div class="mensaje-usuario">
  <h2>Configuraci&oacute;n de Seguridad</h2>
  <p>Bienvenido se&ntilde;or usuario</p>
  <span>&iquest;Necesita informaci&oacute;n adicional?</span>
</div>
```

#### Accent Mapping Reference

| Accented | HTML Entity | Usage in Comments | Usage in Templates |
| -------- | ----------- | ----------------- | ------------------ |
| á        | `&aacute;`  | `a`               | `&aacute;`         |
| é        | `&eacute;`  | `e`               | `&eacute;`         |
| í        | `&iacute;`  | `i`               | `&iacute;`         |
| ó        | `&oacute;`  | `o`               | `&oacute;`         |
| ú        | `&uacute;`  | `u`               | `&uacute;`         |
| ñ        | `&ntilde;`  | `n`               | `&ntilde;`         |
| ¿        | `&iquest;`  | N/A               | `&iquest;`         |
| ¡        | `&iexcl;`   | N/A               | `&iexcl;`          |
